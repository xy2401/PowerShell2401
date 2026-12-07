(function () {
    "use strict";

    const brackets = new Map([["(", ")"], ["[", "]"], ["{", "}"]]);
    const closingBrackets = new Set(brackets.values());
    const sectionHeading = /^\s*\.(SYNOPSIS|DESCRIPTION|PARAMETER|EXAMPLE|INPUTS|OUTPUTS|NOTES|LINK|COMPONENT|ROLE|FUNCTIONALITY|FORWARDHELPTARGETNAME|FORWARDHELPCATEGORY|REMOTEHELPRUNSPACE|EXTERNALHELP)\b(?:\s+(.+?))?\s*$/i;

    function dedent(lines) {
        const contentLines = lines.filter(line => line.trim());
        if (!contentLines.length) return "";
        const indent = Math.min(...contentLines.map(line => line.match(/^\s*/)[0].length));
        return lines.map(line => line.slice(indent).trimEnd()).join("\n").trim();
    }

    function readSections(block) {
        const sections = [];
        let section;
        for (const line of block.split("\n")) {
            const heading = sectionHeading.exec(line);
            if (heading) {
                section = { kind: heading[1].toUpperCase(), label: heading[2] || "", lines: [] };
                sections.push(section);
            } else if (section) {
                section.lines.push(line);
            }
        }
        return sections.map(({ kind, label, lines }) => ({ kind, label, text: dedent(lines) }));
    }

    // Only the script header is tokenized. Attribute arguments, strings and comments
    // can contain delimiters that would otherwise split the parameter declarations.
    function* headerTokens(source) {
        const pattern = /\s+|<#[\s\S]*?#>|#[^\n]*|`\n|@"\n[\s\S]*?^"@|@'\n[\s\S]*?^'@|"(?:`[\s\S]|""|[^"`])*"|'(?:''|[^'])*'|\$(?:\{[^}]+\}|[\p{L}\p{N}_:]+)|[\p{L}\p{N}_]+|\S/gmuy;
        for (const match of source.matchAll(pattern)) {
            const value = match[0];
            if (!value.trim() || value.startsWith("#") || value.startsWith("<#") || value === "`\n") continue;
            yield { value, index: match.index };
        }
    }

    function readBlock(tokens, opening) {
        const expected = [brackets.get(opening)];
        const content = [];
        for (let item = tokens.next(); !item.done; item = tokens.next()) {
            const token = item.value;
            if (brackets.has(token.value)) {
                expected.push(brackets.get(token.value));
            } else if (token.value === expected.at(-1)) {
                expected.pop();
                if (!expected.length) return content;
            }
            content.push(token);
        }
        throw new Error("PowerShell 参数声明的括号未闭合。");
    }

    function splitList(tokens) {
        const entries = [];
        let start = 0;
        let depth = 0;
        for (const [index, { value }] of tokens.entries()) {
            if (brackets.has(value)) {
                depth++;
            } else if (closingBrackets.has(value)) {
                depth--;
            } else if (value === "," && depth === 0) {
                entries.push(tokens.slice(start, index));
                start = index + 1;
            }
        }
        if (start < tokens.length) entries.push(tokens.slice(start));
        return entries;
    }

    function tokenText(source, tokens) {
        if (!tokens.length) return "";
        const last = tokens.at(-1);
        return source.slice(tokens[0].index, last.index + last.value.length);
    }

    function readParameter(source, declaration, descriptions) {
        const tokens = declaration.values();
        let type = "";
        let mandatory;
        let token = tokens.next().value;
        while (token?.value === "[") {
            const attribute = readBlock(tokens, "[");
            if (attribute[1]?.value !== "(") {
                type ||= tokenText(source, attribute);
            } else if (mandatory === undefined && attribute[0].value.toLowerCase() === "parameter") {
                mandatory = splitList(attribute.slice(2, -1)).some(option => {
                    const value = option.map(item => item.value).join("").toLowerCase();
                    return value === "mandatory" || value === "mandatory=$true";
                });
            }
            token = tokens.next().value;
        }
        if (!token?.value.startsWith("$")) {
            throw new Error("无法读取 PowerShell 参数名。");
        }
        const name = token.value.slice(1).replace(/^\{(.*)\}$/, "$1");
        const hasDefault = tokens.next().value?.value === "=";
        return {
            name,
            type: type || "object",
            mandatory: mandatory ?? false,
            defaultValue: hasDefault ? tokenText(source, [...tokens]) : "",
            description: descriptions.get(name.toLowerCase()) || ""
        };
    }

    function readParameters(source, descriptions) {
        const tokens = headerTokens(source);
        let token = tokens.next().value;
        while (token?.value === "[") {
            readBlock(tokens, "[");
            token = tokens.next().value;
        }
        if (token?.value.toLowerCase() !== "param" || tokens.next().value?.value !== "(") return [];
        return splitList(readBlock(tokens, "(")).map(entry => readParameter(source, entry, descriptions));
    }

    function readExample(text) {
        const blankLine = text.search(/\n[ \t]*\n/);
        const exampleCode = blankLine < 0 ? text : text.slice(0, blankLine);
        return {
            code: exampleCode.replace(/^\s*#\s*ExampleId\s*:[^\n]*(?:\n|$)/i, "").trim(),
            description: blankLine < 0 ? "" : text.slice(blankLine).trim()
        };
    }

    function parse(name, input) {
        const source = input.replace(/\r\n?/g, "\n");
        const help = Array.from(source.matchAll(/<#([\s\S]*?)#>/g), match => match[1])
            .find(block => /^\s*\.SYNOPSIS\b/im.test(block));
        if (help === undefined) throw new Error(`找不到 ${name} 的 PowerShell 注释帮助。`);

        const sections = readSections(help);
        const textOf = kind => sections.find(section => section.kind === kind)?.text || "";
        const descriptions = new Map(sections
            .filter(section => section.kind === "PARAMETER")
            .map(section => [section.label.toLowerCase(), section.text]));
        const notes = textOf("NOTES");
        const requires = notes.match(/^[ \t]*Requires[ \t]*:[ \t]*(.+)$/im)?.[1] || "";
        return {
            name,
            synopsis: textOf("SYNOPSIS"),
            description: textOf("DESCRIPTION"),
            notes: notes.split("\n").filter(line => !/^\s*Requires\s*:/i.test(line)).join("\n").trim(),
            requires: requires.split(",").map(item => item.trim()).filter(Boolean),
            parameters: readParameters(source, descriptions),
            examples: sections.filter(section => section.kind === "EXAMPLE").map(section => readExample(section.text))
        };
    }

    function tableText(text) {
        return text.replaceAll("|", "\\|").replaceAll("\n", "<br>");
    }

    function render(help, { title = help.name, invocation = "pw2401 " + help.name } = {}) {
        const syntax = [invocation];
        for (const parameter of help.parameters) {
            const argument = `-${parameter.name} <${parameter.type}>`;
            syntax.push(parameter.mandatory ? argument : `[${argument}]`);
        }

        const fence = "```";
        const lines = [
            `# ${title}`, "", help.synopsis, "",
            "## 用法", "", fence + "powershell", syntax.join(" "), fence, "",
            "## 说明", "", help.description
        ];
        if (help.parameters.length) {
            lines.push("", "## 参数", "", "| 参数 | 类型 | 必需 | 默认值 | 说明 |", "|---|---|---:|---|---|");
            for (const { name, type, mandatory, defaultValue, description } of help.parameters) {
                lines.push(`| \`-${name}\` | \`${type}\` | ${mandatory ? "是" : "否"} | ${tableText(defaultValue || "—")} | ${tableText(description)} |`);
            }
        }
        if (help.requires.length) lines.push("", "## 依赖", "", help.requires.join(", "));
        if (help.examples.length) {
            lines.push("", "## 示例");
            for (const [index, example] of help.examples.entries()) {
                lines.push("", `### 示例 ${index + 1}`, "", fence + "powershell", example.code, fence);
                if (example.description) lines.push("", example.description);
            }
        }
        if (help.notes) lines.push("", "## 备注", "", help.notes);
        return lines.join("\n") + "\n";
    }

    const route = /^\/(commands|standalone)\/((?!_sidebar(?:\.md)?$)[\w-]+)(?:\.md)?$/;
    const pages = new Map();

    async function readPage(group, name) {
        if (group === "commands" && /^(?:sys-)?debug-/i.test(name)) {
            throw new Error("找不到脚本 " + name);
        }
        const folder = group === "commands" ? "functions" : "standalone";
        const response = await fetch(new URL(folder + "/" + name + ".ps1", document.baseURI), { cache: "no-cache" });
        if (!response.ok) throw new Error("无法读取脚本 " + name + " (HTTP " + response.status + ")");
        const help = parse(name, await response.text());
        return group === "commands"
            ? render(help)
            : render(help, { title: name + ".ps1", invocation: "./standalone/" + name + ".ps1" });
    }

    function getPage(path) {
        const match = route.exec(path);
        if (!match) return undefined;
        const [, group, name] = match;
        const key = group + "/" + name;
        if (!pages.has(key)) pages.set(key, readPage(group, name));
        return pages.get(key);
    }

    function renderRoute(path, _match, next) {
        getPage(path).then(next, error => {
            console.error(error);
            next("# 无法加载脚本帮助\n\n请检查命令链接或刷新页面。");
        });
    }

    function search(hook) {
        hook.init(() => {
            // Docsify 搜索使用页面文件 URL，虚拟帮助页使用同一份内存内容。
            const getStaticFile = Docsify.get;
            const root = new URL("./", document.baseURI);
            Docsify.get = (file, ...options) => {
                const url = new URL(file, root);
                const page = url.href.startsWith(root.href)
                    ? getPage(url.pathname.slice(root.pathname.length - 1))
                    : undefined;
                return page ?? getStaticFile(file, ...options);
            };
        });
    }

    globalThis.Pw2401Help = { parse, render, route, renderRoute, search };
})();
