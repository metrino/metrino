import { defineConfig } from 'vitepress'

// https://vitepress.dev/reference/site-config
export default defineConfig({
  title: "Secure and AI Enabled Federated Data Dashboarding",
  base: "/metrino/",
  description: "A VitePress Site",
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
        text: 'Examples',
        items: [
          { text: 'Markdown Examples', link: '/markdown-examples' },
          { text: 'Runtime API Examples', link: '/api-examples' }
        ]
      },
      {
        text: 'Deployment',
        items: [
          { text: 'Helm Chart Options', link: '/helm' }
        ]
      },
      {
        text: 'Trino',
        items: [
          { text: 'Overview', link: '/trino/overview' }
        ]
      }
    ],

    socialLinks: [
      { icon: 'github', link: 'https://github.com/kemley76/vt-cs-capstone' }
    ]
  }
})
