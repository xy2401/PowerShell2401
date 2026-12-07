(() => {
    const siteRoot = new URL('./', document.baseURI);
    const docsRoot = new URL('docs/', siteRoot);
    const commandRoute = /^\/commands\/([\w-]+)(?:\.md)?$/;
    const commandHelp = new Map();
    let commandNames;
    let indexPage;

    async function readText(relativePath) {
        const response = await fetch(new URL(relativePath, siteRoot), { cache: 'no-cache' });
        if (!response.ok) {
            throw new Error('无法读取 ' + relativePath + ' (HTTP ' + response.status + ')');
        }
        return response.text();
    }

    function getCommandNames() {
        // 静态服务器不一定提供目录列表，侧栏提供已公开命令的文件名。
        commandNames ??= readText('docs/_sidebar.md').then(sidebar => new Set(
            Array.from(sidebar.matchAll(/\]\(\/commands\/([\w-]+)\.md\)/g), match => match[1])
        ));
        return commandNames;
    }

    function getHelp(name) {
        if (!commandHelp.has(name)) {
            commandHelp.set(name, getCommandNames().then(names => {
                if (!names.has(name)) throw new Error('找不到命令 ' + name);
                return readText('functions/' + name + '.ps1');
            }).then(source => Pw2401Help.parse(name, source)));
        }
        return commandHelp.get(name);
    }

    function getIndexPage() {
        indexPage ??= getCommandNames().then(async names => {
            const commands = [...names].sort((left, right) => left.localeCompare(right, 'en'));
            const rows = await Promise.all(commands.map(async name => {
                const link = '[' + name + '](/commands/' + name + '.md)';
                try {
                    const help = await getHelp(name);
                    const description = help.synopsis.replaceAll('|', '\\|').replace(/\s*\n\s*/g, ' ');
                    const requirements = help.requires.join(', ').replaceAll('|', '\\|');
                    return '| ' + link + ' | ' + description + ' | ' + (requirements || '仅文档') + ' |';
                } catch (error) {
                    console.error(error);
                    return '| ' + link + ' | 无法读取命令帮助 | — |';
                }
            }));

            return [
                '# pw2401 命令文档',
                '',
                '以下文档由各命令的 PowerShell 注释帮助生成。',
                '',
                '| 命令 | 说明 | 依赖 |',
                '|---|---|---|',
                ...rows,
            ].join('\n');
        });
        return indexPage;
    }

    function renderRoute(page, next) {
        page.then(next, error => {
            console.error(error);
            const message = siteRoot.protocol === 'file:'
                ? '请通过静态 HTTP 服务访问仓库根目录。'
                : '请检查命令链接或刷新页面。';
            next('# 无法加载文档\n\n' + message);
        });
    }

    function searchGeneratedPages(hook) {
        hook.init(() => {
            // 搜索插件从文件 URL 读取 Markdown，命令页和首页使用同一份浏览器生成的内容。
            const getStaticFile = Docsify.get;
            Docsify.get = (file, ...options) => {
                const url = new URL(file, siteRoot);
                if (url.href.startsWith(docsRoot.href)) {
                    const path = url.pathname.slice(docsRoot.pathname.length - 1);
                    if (path === '/README.md') return getIndexPage();
                    const command = commandRoute.exec(path);
                    if (command) return getHelp(command[1]).then(Pw2401Help.render);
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
        basePath: docsRoot.pathname,
        loadSidebar: true,
        alias: {
            '/.*/_sidebar.md': '/_sidebar.md',
        },
        auto2top: true,
        collapseSidebarGroups: true,
        collapsibleSidebarGroups: true,
        subMaxLevel: 2,
        routes: {
            '^/(?:README(?:\\.md)?)?$'(_route, _matched, next) {
                renderRoute(getIndexPage(), next);
            },
            [commandRoute.source](_route, match, next) {
                renderRoute(getHelp(match[1]).then(Pw2401Help.render), next);
            },
        },
        plugins: [searchGeneratedPages],
        search: {
            paths: 'auto',
            maxAge: 0,
            insertAfter: '.app-name',
            depth: 4,
            placeholder: '搜索命令、参数或示例',
            noData: '没有匹配的文档',
            namespace: 'powershell2401-help',
            resultSource: 'page',
        },
    };
})();
