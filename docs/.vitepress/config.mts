import { defineConfig } from 'vitepress'

// https://vitepress.dev/reference/site-config
export default defineConfig({
  title: "Secure and AI Enabled Federated Data Dashboarding",
  base: "/metrino/",
  description: "A VitePress Site",
  themeConfig: {
    // https://vitepress.dev/reference/default-theme-config
    nav: [
      { text: 'Home', link: '/' },
      { text: 'Deployment', link: '/deployment' },
      { text: 'Cloud', link: '/cloud/' },
      { text: 'AI and LLM', link: '/ai/' },
      { text: 'Cost', link: '/cost' }
    ],

    sidebar: [
      {
        text: 'Examples',
        items: [
          { text: 'Markdown Examples', link: '/markdown-examples' },
          { text: 'Runtime API Examples', link: '/api-examples' },
          { text: 'Identity and Access', link: '/identity-and-access' },
          { text: 'Deployment', link: '/deployment' }
        ]
      },
      {
        text: 'Trino',
        items: [
          { text: 'Overview', link: '/trino/overview' }
        ]
      },
      {
        text: 'Cloud',
        items: [
          { text: 'Overview and options', link: '/cloud/' },
          { text: 'AWS', link: '/cloud/aws' },
          { text: 'Google Cloud', link: '/cloud/gcp' },
          { text: 'Azure', link: '/cloud/azure' },
          { text: 'Cost', link: '/cost' }
        ]
      },
      {
        text: 'AI and LLM',
        items: [
          { text: 'Overview', link: '/ai/' },
          { text: 'Metabase MCP server', link: '/ai/mcp' }
        ]
      }
    ],

    socialLinks: [
      { icon: 'github', link: 'https://github.com/kemley76/vt-cs-capstone' }
    ]
  }
})
