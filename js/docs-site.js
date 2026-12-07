(() => {
    const siteRoot = new URL('./', document.baseURI);
    const groups = {
        commands: {
            directory: 'functions',
            title: 'pw2401 命令文档',
            introduction: '通过 pw2401 运行下列命令。',
        },
        standalone: {
            directory: 'standalone',
            title: '独立脚本',
            introduction: '在仓库根目录运行下列脚本，或使用脚本的绝对路径。',
        },
    };
    const homeRoute = /^\/(?:README(?:\.md)?)?$/;
    const standaloneIndexRoute = /^\/standalone(?:\.md)?\/?$/;
    const scriptRoute = /^\/(commands|standalone)\/([\w-]+)(?:\.md)?$/;
    const scriptHelp = new Map();
    const indexPages = new Map();
    let sidebarScripts;

    function getSidebarScripts() {
        const sidebarPath = new URL('_sidebar.md', siteRoot).pathname;
        sidebarScripts ??= new Promise((resolve, reject) => {
            // Use the same file and request cache as the Docsify sidebar.
            Docsify.get(sidebarPath).then(resolve, () => reject(new Error('无法读取 _sidebar.md')));
        }).then(markdown => {
            const scripts = { commands: new Set(), standalone: new Set() };
            for (const [, group, name] of markdown.matchAll(/\]\(\/(commands|standalone)\/([\w-]+)\.md\)/g)) {
                scripts[group].add(name);
            }
            return scripts;
        });
        return sidebarScripts;
    }

    async function readHelp(group, name) {
        const scripts = await getSidebarScripts();
        if (!scripts[group].has(name)) throw new Error('找不到脚本 ' + name);
        const relativePath = groups[group].directory + '/' + name + '.ps1';
        const response = await fetch(new URL(relativePath, siteRoot), { cache: 'no-cache' });
        if (!response.ok) {
            throw new Error('无法读取 ' + relativePath + ' (HTTP ' + response.status + ')');
        }
        return Pw2401Help.parse(name, await response.text());
    }

    function getHelp(group, name) {
        const key = group + '/' + name;
        if (!scriptHelp.has(key)) {
            scriptHelp.set(key, readHelp(group, name));
        }
        return scriptHelp.get(key);
    }

    function scriptLink(group, name) {
        const label = group === 'standalone' ? name + '.ps1' : name;
        return '[' + label + '](/' + group + '/' + name + '.md)';
    }

    async function renderIndex(group) {
        const { title, introduction } = groups[group];
        const scripts = await getSidebarScripts();
        const names = [...scripts[group]].sort((left, right) => left.localeCompare(right, 'en'));
        const rows = await Promise.all(names.map(async name => {
            const link = scriptLink(group, name);
            try {
                const help = await getHelp(group, name);
                const description = help.synopsis.replaceAll('|', '\\|').replace(/\s*\n\s*/g, ' ');
                const requirements = help.requires.join(', ').replaceAll('|', '\\|');
                return '| ' + link + ' | ' + description + ' | ' + (requirements || '—') + ' |';
            } catch (error) {
                console.error(error);
                return '| ' + link + ' | 无法读取脚本帮助 | — |';
            }
        }));
        return [
            '# ' + title,
            '',
            introduction,
            '',
            '| ' + (group === 'standalone' ? '脚本' : '命令') + ' | 说明 | 依赖 |',
            '|---|---|---|',
            ...rows,
        ].join('\n');
    }

    function getIndexPage(group) {
        if (!indexPages.has(group)) indexPages.set(group, renderIndex(group));
        return indexPages.get(group);
    }

    function getPage(path) {
        if (homeRoute.test(path)) return getIndexPage('commands');
        if (standaloneIndexRoute.test(path)) return getIndexPage('standalone');
        const script = scriptRoute.exec(path);
        if (!script) return undefined;
        const [, group, name] = script;
        return getHelp(group, name).then(help => group === 'standalone'
            ? Pw2401Help.render(help, { title: name + '.ps1', invocation: './standalone/' + name + '.ps1' })
            : Pw2401Help.render(help));
    }

    function renderRoute(path, _matched, next) {
        getPage(path).then(next, error => {
            console.error(error);
            const message = siteRoot.protocol === 'file:'
                ? '请通过静态 HTTP 服务访问仓库根目录。'
                : '请检查命令链接或刷新页面。';
            next('# 无法加载文档\n\n' + message);
        });
    }

    function searchGeneratedPages(hook) {
        hook.init(() => {
            // 搜索插件按文件 URL 请求内容，给它提供与页面相同的内存 Markdown。
            const getStaticFile = Docsify.get;
            Docsify.get = (file, ...options) => {
                const url = new URL(file, siteRoot);
                if (url.href.startsWith(siteRoot.href)) {
                    const path = url.pathname.slice(siteRoot.pathname.length - 1);
                    const page = getPage(path);
                    if (page) return page;
                }
                return getStaticFile(file, ...options);
            };
        });
    }

    const legacyStandalonePages = new Map([
        ['chrome-profileps1', 'chrome-profile'],
        ['antigravity-2401ps1', 'antigravity-2401'],
        ['antigravity-ide-2401ps1', 'antigravity-ide-2401'],
        ['codex-2401ps1', 'codex-2401'],
        ['proxy-2401ps1', 'proxy-2401'],
        ['mvn-profileps1', 'mvn-profile'],
        ['ff_masonryps1', 'ff_masonry'],
        ['chrome-实例启动器', 'chrome-profile'],
        ['单预设应用启动器', 'antigravity-2401'],
        ['当前终端的代理切换', 'proxy-2401'],
        ['maven-和-jdk-版本组合', 'mvn-profile'],
        ['图片瀑布流拼接', 'ff_masonry'],
        ['应用启动器的通用选项', 'codex-2401'],
    ]);

    function redirectLegacyStandalonePage() {
        const [route, query] = window.location.hash.slice(1).split('?');
        if (route !== '/standalone') return;
        const id = new URLSearchParams(query).get('id');
        const page = legacyStandalonePages.get(id);
        if (page) window.location.replace('#/standalone/' + page);
    }

    redirectLegacyStandalonePage();
    window.addEventListener('hashchange', redirectLegacyStandalonePage);

    window.$docsify = {
        name: 'PowerShell2401',
        basePath: siteRoot.pathname,
        loadSidebar: true,
        alias: {
            '/.*/_sidebar\\.md': '/_sidebar.md',
        },
        auto2top: true,
        collapseSidebarGroups: true,
        collapsibleSidebarGroups: true,
        subMaxLevel: 2,
        routes: {
            [homeRoute.source]: renderRoute,
            [standaloneIndexRoute.source]: renderRoute,
            [scriptRoute.source]: renderRoute,
        },
        plugins: [searchGeneratedPages],
        search: {
            paths: 'auto',
            maxAge: 0,
            insertAfter: '.app-name',
            depth: 4,
            placeholder: '搜索命令、参数或示例',
            noData: '没有匹配的文档',
            namespace: 'powershell2401-source-help',
            resultSource: 'page',
        },
    };
})();
