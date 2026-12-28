// Makes the documentation pages of the website, site/docs/, from the guides in docs/, and copies the
// pictures next to them. Fails if a link between guides leads nowhere.
import { cp, mkdir, readFile, rm, writeFile } from 'node:fs/promises'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { Marked } from 'marked'

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const site = join(root, 'site')
const repo = 'https://github.com/akamachinecode/padbar'

// The order is that of the menu. The first one is /docs/ itself.
const guides = [
  { file: 'install', menu: 'Install', about: 'Install, allow, update and remove Padbar on a Mac.' },
  { file: 'use', menu: 'Use it', about: 'The panel with the trackpad, the keyboard or the mouse, and what each control does.' },
  { file: 'customise', menu: 'Change the controls', about: 'The editor, and the file behind it: controls, actions and pages for each app.' },
  { file: 'how-it-works', menu: 'How it works', about: 'Permissions, privacy and the private APIs Padbar uses.' },
  { file: 'troubleshooting', menu: 'Troubleshooting', about: 'What to do when Padbar, a display or a list does not respond.' },
]
const address = (guide) => (guide === guides[0] ? '' : `${guide.file}/`)
const plain = (html) => html.replace(/<[^>]+>/g, '')
const slug = (html) => plain(html).toLowerCase().replace(/&[a-z]+;|[^\p{L}\p{N}\s-]/gu, '').trim().replace(/\s+/g, '-')

const anchors = new Map(), links = []

async function render(guide) {
  const up = guide === guides[0] ? '' : '../'
  const sections = [], ids = new Set()
  anchors.set(guide.file, ids)
  const marked = new Marked({
    renderer: {
      heading({ tokens, depth }) {
        const text = this.parser.parseInline(tokens), id = slug(text)
        ids.add(id)
        if (depth === 1) return `<h1>${text}</h1>\n`
        if (depth === 2) sections.push({ id, text: plain(text) })
        return `<h${depth} id="${id}"><a class="anchor" href="#${id}">${text}</a></h${depth}>\n`
      },
      table(token) {
        const cells = (row, tag) => `<tr>${row.map((cell) => `<${tag}>${this.parser.parseInline(cell.tokens)}</${tag}>`).join('')}</tr>`
        return `<div class="table"><table><thead>${cells(token.header, 'th')}</thead><tbody>${token.rows.map((row) => cells(row, 'td')).join('')}</tbody></table></div>\n`
      },
      link({ href, tokens }) {
        const text = this.parser.parseInline(tokens)
        const local = href.match(/^(?:([\w-]+)\.md)?(?:#(.*))?$/)
        if (!local) {
          if (!/^https?:/.test(href)) throw new Error(`docs/${guide.file}.md: ${href} is not a guide or a web address`)
          return `<a href="${href}">${text}</a>`
        }
        const target = guides.find(({ file }) => file === (local[1] ?? guide.file))
        links.push({ from: guide.file, to: local[1] ?? guide.file, id: local[2], href })
        const page = !target || target === guide ? '' : `${up}${address(target)}` || './'
        return `<a href="${page}${local[2] ? `#${local[2]}` : ''}">${text}</a>`
      },
      image({ href, text }) {
        const picture = (theme) => `<img class="for-${theme}" src="${up}../${href.replace('-light.', `-${theme}.`)}" alt="${text}" loading="lazy">`
        return `<figure>${picture('light')}${picture('dark')}</figure>`
      },
    },
  })
  const source = await readFile(join(root, 'docs', `${guide.file}.md`), 'utf8')
  const content = marked.parse(source).replace(/<p>(<figure>.*?<\/figure>)<\/p>/g, '$1')
  return { up, content, sections, title: source.match(/^# (.*)/)[1] }
}

function page(guide, { up, content, sections, title }) {
  const at = guides.indexOf(guide), next = guides[at + 1]
  const home = `${up}../`
  const menu = guides.map((other) => {
    const here = other === guide
    const inside = here ? `<ul>${sections.map(({ id, text }) => `<li><a href="#${id}">${text}</a></li>`).join('')}</ul>` : ''
    return `<li><a href="${here ? './' : up + address(other) || './'}"${here ? ' aria-current="page"' : ''}>${other.menu}</a>${inside}</li>`
  }).join('\n        ')
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${title} · Padbar</title>
  <meta name="description" content="${guide.about}">
  <link rel="canonical" href="https://akamachinecode.github.io/padbar/docs/${address(guide)}">
  <link rel="icon" type="image/svg+xml" href="${home}icon.svg">
  <script src="${home}theme.js"></script>
  <link rel="stylesheet" href="${home}style.css">
</head>
<body class="docs">
  <a class="skip" href="#content">Skip to the guide</a>
  <header class="top">
    <a class="brand" href="${home}"><img src="${home}icon.svg" alt="" width="28" height="28">Padbar</a>
    <nav aria-label="Main">
      <a href="${up || './'}" aria-current="true">Docs</a>
      <a href="${repo}">GitHub</a>
      <button type="button" class="theme" aria-label="Theme"></button>
      <a class="button small" href="${home}#download">Download</a>
    </nav>
  </header>
  <div class="guide">
    <nav class="menu" aria-label="Guides">
      <ul>
        ${menu}
      </ul>
    </nav>
    <main id="content" class="prose">
${content}
      <footer class="after">
        ${next ? `<a class="next" href="${up}${address(next)}">Next: ${next.menu}</a>` : ''}
        <a class="edit" href="${repo}/edit/main/docs/${guide.file}.md">Improve this page</a>
      </footer>
    </main>
  </div>
</body>
</html>
`
}

await rm(join(site, 'docs'), { recursive: true, force: true })
await cp(join(root, 'docs', 'images'), join(site, 'images'), { recursive: true })
await cp(join(root, 'assets', 'icon.svg'), join(site, 'icon.svg'))
for (const guide of guides) {
  const folder = join(site, 'docs', address(guide))
  await mkdir(folder, { recursive: true })
  await writeFile(join(folder, 'index.html'), page(guide, await render(guide)))
}
const broken = links.filter(({ to, id }) => !anchors.has(to) || (id && !anchors.get(to).has(id)))
if (broken.length) throw new Error(`broken links:\n${broken.map(({ from, href }) => `  docs/${from}.md: ${href}`).join('\n')}`)
console.log(`site/docs: ${guides.length} guides, ${links.length} links between them`)
