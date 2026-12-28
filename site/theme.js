// Light, dark or the system's. Runs before the page is drawn, so it never flashes.
(() => {
  const root = document.documentElement, dark = matchMedia('(prefers-color-scheme: dark)')
  const names = { system: 'Theme: the system’s', light: 'Theme: light', dark: 'Theme: dark' }
  let choice = 'system'
  try { choice = localStorage.getItem('theme') ?? 'system' } catch {}
  if (!(choice in names)) choice = 'system'
  const show = () => {
    root.dataset.theme = choice === 'system' ? (dark.matches ? 'dark' : 'light') : choice
    root.dataset.choice = choice
    for (const button of document.querySelectorAll('.theme')) button.ariaLabel = button.title = names[choice]
  }
  show()
  dark.addEventListener('change', show)
  addEventListener('DOMContentLoaded', () => {
    show()
    for (const button of document.querySelectorAll('.theme')) {
      button.addEventListener('click', () => {
        const all = Object.keys(names)
        choice = all[(all.indexOf(choice) + 1) % all.length]
        try { localStorage.setItem('theme', choice) } catch {}
        show()
      })
    }
  })
})()
