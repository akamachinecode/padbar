// The download buttons go straight to the file of the latest release. Without this, or if GitHub does
// not answer, they go to its page.
const site = 'https://api.github.com/repos/akamachinecode/padbar/releases/latest'
try {
  const answer = await fetch(site, { headers: { accept: 'application/vnd.github+json' } })
  if (answer.ok) {
    const release = await answer.json(), image = release.assets.find(({ name }) => name.endsWith('.dmg'))
    if (image) {
      for (const link of document.querySelectorAll('[data-download]')) link.href = image.browser_download_url
      for (const text of document.querySelectorAll('[data-version]')) text.textContent = `Version ${release.tag_name.replace(/^v/, '')}, ${(image.size / 1e6).toFixed(1)} MB`
    }
  }
} catch {}

for (const button of document.querySelectorAll('[data-copy]')) {
  button.addEventListener('click', async () => {
    const code = button.previousElementSibling
    try {
      await navigator.clipboard.writeText(code.textContent)
      button.textContent = 'Copied'
    } catch {
      getSelection().selectAllChildren(code)
      button.textContent = 'Press ⌘C'
    }
    setTimeout(() => { button.textContent = 'Copy' }, 2000)
  })
}

const tabs = [...document.querySelectorAll('[role="tab"]')], shot = document.getElementById('shot')
function open(tab) {
  for (const other of tabs) { other.ariaSelected = String(other === tab); other.tabIndex = other === tab ? 0 : -1 }
  shot.setAttribute('aria-labelledby', tab.id)
  for (const theme of ['light', 'dark']) Object.assign(shot.querySelector(`.for-${theme}`), { src: `images/${tab.dataset.shot}-${theme}.webp`, alt: tab.dataset.alt })
}
for (const tab of tabs) {
  tab.addEventListener('click', () => open(tab))
  tab.addEventListener('keydown', ({ key }) => {
    const step = { ArrowRight: 1, ArrowLeft: -1 }[key]
    if (!step) return
    const next = tabs[(tabs.indexOf(tab) + step + tabs.length) % tabs.length]
    open(next)
    next.focus()
  })
}
