import { defineConfig } from 'vitepress'

// https://vitepress.dev/reference/site-config
export default defineConfig({
	title: "Metrino",
	base: "/metrino/",
	description: "A VitePress Site",
	// Links to local dev servers (e.g. http://localhost:8080) can't be checked at build time.
	ignoreDeadLinks: 'localhostLinks',
	themeConfig: {
		// https://vitepress.dev/reference/default-theme-config
		// Built-in search: the index is made at build time and searched in the browser, so it needs no service.
		// https://vitepress.dev/reference/default-theme-search#local-search
		search: {
			provider: 'local'
		},

		nav: [
			{ text: 'Home', link: '/' },
			{ text: 'Examples', link: '/markdown-examples' }
		],

		sidebar: [
			{
				text: 'Introduction',
				items: [
					{ text: 'What is Metrino?', link: '/introduction' },
					{ text: 'Getting Started', link: '/getting-started' },
				]
			},
			{
				text: 'Deployment',
				items: [
					{ text: 'Overview', link: '/deployment' },
					{ text: 'Setting up Metabase', link: '/metabase-setup' },
					{ text: 'Web Panel', link: '/web-panel' },
					{ text: 'Direct Access to Trino', link: '/direct-access' },
					{ text: 'Working with Your Cluster', link: '/cluster-tools' },
					{ text: 'Helm Chart Options', link: '/helm' }
				]
			},
			{
				text: 'Security',
				items: [
					{ text: 'Overview', link: '/security' },
					{ text: 'Open Policy Agent', link: '/opa' },
				]
			},
			{
				text: 'Examples',
				items: [
					{ text: 'Markdown Examples', link: '/markdown-examples' },
					{ text: 'Runtime API Examples', link: '/api-examples' }
				]
			},
			{
				text: 'Trino',
				items: [
					{ text: 'Overview', link: '/trino/overview' },
                    { text: 'Adding Connectors', link: '/trino/add-connector' },
                    { text: 'Trino CLI', link: '/trino/trino-cli' },
                    { text: 'Adding Connector Plugins Via Helm', link: '/trino/adding-connectors-plugins-via-helm' }
				]
			}
		],
	}
})
