import { useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import { CheckIcon, ChevronDownIcon, ChevronRightIcon, Loader2Icon, SearchIcon } from 'lucide-react'
import { toast } from 'sonner'
import { Button } from '@/components/ui/button'
import { ButtonGroup } from '@/components/ui/button-group'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/components/ui/dropdown-menu'
import { Tooltip, TooltipContent, TooltipTrigger } from '@/components/ui/tooltip'
import { TheiaMark } from '@/components/header'
import { ProjectDetail } from '@/components/project-page'
import { KIND_LABEL, looksLikeAsk } from '@/intent'
import { age, commitTitle, groupByVorhaben, inboxContext, inboxHeadline, isDemo, macState, message, note, openResult, vorhabenOf, type InboxItem, type InboxLink, type Project, type Result } from '@/theia'
import { cn } from '@/lib/utils'
import { inboxRoute, navigate, planerRoute, projectRoute } from '@/route'
import { originIn } from '@/shown'

/** Schwarze Startfläche: Suche in der Mitte, darunter das letzte Projekt, dann der Eingang. */
export function TheiaHome({ inbox, inboxLink, last, query, setQuery, searching, asking, reply, filter, results, selected, setSelected, pickResult, askQuery, onInbox, onRefresh }: {
  inbox: InboxItem[]
  inboxLink: InboxLink
  last?: Project
  query: string
  setQuery: (text: string) => void
  searching: boolean
  asking: boolean
  reply: string
  filter: string
  results: Result[]
  selected: number
  setSelected: (n: number) => void
  pickResult: (result: Result) => void
  askQuery: () => void
  onInbox: (item: InboxItem, state: 'accepted' | 'rejected') => void
  onRefresh: () => void
}) {
  const [leaving, setLeaving] = useState<string[]>([])
  const scroller = useRef<HTMLDivElement>(null)
  const shown = filter ? inbox.filter((n) => n.kind === filter) : inbox
  const grouped = groupByVorhaben(shown)
  // Letztes Projekt kommt nach dem ersten Zeichnen. Beim Einblenden stellt WKWebView die alte Lage oft wieder her.
  useLayoutEffect(() => {
    const el = scroller.current
    if (!el) return
    const reset = () => { el.scrollTop = 0; el.scrollLeft = 0 }
    reset()
    const shown = () => { reset(); requestAnimationFrame(reset); window.setTimeout(reset, 50) }
    window.addEventListener('theia-reset-scroll', shown)
    return () => window.removeEventListener('theia-reset-scroll', shown)
  }, [last?.id, searching, filter])
  const take = (item: InboxItem, state: 'accepted' | 'rejected') => {
    if (leaving.includes(item.id)) return
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) { onInbox(item, state); return }
    setLeaving((old) => [...old, item.id])
    window.setTimeout(() => onInbox(item, state), 200)
  }
  return (
    // Gleiche Zeilen oben und unten: die Suche sitzt vertikal in der Fenstermitte, der Inhalt darunter rutscht mit.
    <div className="grid h-full grid-rows-[1fr_auto_1fr]">
      {/* Theia sitzt über der Suche, dort wo früher das Gesicht stand. */}
      <div className="flex items-end justify-center pb-8">
        <h1 aria-label="Theia">
          <TheiaMark title onClick={() => { setQuery(''); navigate('uebersicht') }} />
        </h1>
      </div>
      <div className="flex justify-center px-4">
        <div className="relative w-full max-w-2xl">
          <label className="search-field flex h-14 w-full items-center gap-3 rounded-full px-6 transition-[background] duration-200">
            <SearchIcon className="size-5 shrink-0 text-muted-foreground" />
            <input data-search autoFocus aria-label="Suchen oder fragen" value={query} placeholder="Suchen oder fragen"
              onChange={(e) => setQuery(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') {
                  e.preventDefault()
                  if (searching && results[selected] && (selected > 0 || !looksLikeAsk(query))) { pickResult(results[selected]); return }
                  askQuery()
                  return
                }
                if (!searching) return
                if (e.key === 'ArrowDown') { e.preventDefault(); setSelected(Math.min(selected + 1, Math.max(results.length - 1, 0))) }
                if (e.key === 'ArrowUp') { e.preventDefault(); setSelected(Math.max(selected - 1, 0)) }
                if (e.key === 'Escape' && query) { e.preventDefault(); setQuery('') }
              }}
              className="type-body min-w-0 flex-1 bg-transparent text-left outline-none" />
          </label>
          <InboxLinkDot status={inboxLink} onRefresh={onRefresh} />
        </div>
      </div>
      <div ref={scroller} data-scroll className="flex justify-center overflow-x-hidden overflow-y-auto px-4 pt-20 pb-8">
        <div className="w-full max-w-2xl">
          {asking && <p className="type-meta pt-2 text-center">Einen Moment …</p>}
          {!asking && reply && !searching && !filter && <p className="type-meta mb-4 text-center">{reply}</p>}
          {searching && !asking ? (
            <SearchHits results={results} selected={selected} setSelected={setSelected} pick={pickResult} query={query} />
          ) : !asking && (
            <div>
              {last && !filter && <ProjectRow project={last} compact />}
              {filter && <p className="type-meta mb-3">{KIND_LABEL[filter] ?? filter}</p>}
              <ul className={last && !filter ? 'mt-8' : undefined}>
                {shown.length === 0 && inboxLink === 'live' && <li className="type-meta text-center">Nichts Neues.</li>}
                {grouped.groups.map((group) => (
                  <li key={group.name} className="inbox-vorhaben">
                    <p className="type-meta px-3 pt-3">{group.name}</p>
                    <ul>
                      {group.items.map((n) => (
                        <li key={n.id} className={leaving.includes(n.id) ? 'inbox-item out' : 'inbox-item'}>
                          <div>
                            <InboxRow item={n} onInbox={take} />
                          </div>
                        </li>
                      ))}
                    </ul>
                  </li>
                ))}
                {grouped.loose.map((n) => (
                  <li key={n.id} className={leaving.includes(n.id) ? 'inbox-item out' : 'inbox-item'}>
                    <div>
                      <InboxRow item={n} onInbox={take} />
                    </div>
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}

const INBOX_LINK: Record<InboxLink, { color: string; label: string }> = {
  live: { color: 'bg-ok', label: 'Infos sind aktuell' },
  loading: { color: 'bg-brand', label: 'Infos werden geladen' },
  error: { color: 'bg-destructive', label: 'Keine Verbindung zu Gaia' },
}

/** Kleiner Punkt rechts neben der Suche: grün aktuell, Kreisel lädt, rot ohne Verbindung. Ein Klick lädt Eingang, Planer und Repos neu. */
function InboxLinkDot({ status, onRefresh }: { status: InboxLink; onRefresh: () => void }) {
  const { color, label } = INBOX_LINK[status]
  return (
    <Tooltip>
      <TooltipTrigger asChild>
        <button type="button" aria-label={`${label}. Infos neu laden`} onClick={onRefresh} disabled={status === 'loading'}
          className="absolute top-1/2 left-full ml-1 flex size-6 -translate-y-1/2 items-center justify-center disabled:opacity-100">
          {status === 'loading'
            ? <Loader2Icon role="status" aria-label={label} className="size-3.5 animate-spin text-brand" />
            : <span role="status" className={cn('size-2 rounded-full', color)} />}
        </button>
      </TooltipTrigger>
      <TooltipContent side="right">{label}</TooltipContent>
    </Tooltip>
  )
}

/** Projektliste wie this.design. Ein Klick klappt das Projekt auf. */
export function ProjectList({ projects, loading, expanded }: {
  projects: Project[]; loading: boolean; expanded?: Project
}) {
  const local = projects.filter((p) => macState(p).local)
  const remote = projects.filter((p) => !macState(p).local)
  if (expanded) return <ProjectDetail project={expanded} />
  return (
    <div>
      <div className="mb-6 flex items-baseline justify-between gap-4">
        <h1 className="type-title">Projekte</h1>
        <button type="button" onClick={() => navigate('neu')} className="type-body text-muted-foreground hover:text-foreground">Neues Projekt</button>
      </div>
      {loading && projects.length === 0 && <p className="type-meta">Projekte werden geladen …</p>}
      {local.length > 0 && (
        <ul>
          {local.map((p) => <li key={p.id}><ProjectRow project={p} /></li>)}
        </ul>
      )}
      {remote.length > 0 && (
        <section className={local.length > 0 ? 'mt-8' : undefined}>
          <h2 className="type-heading mb-2 px-3">andere</h2>
          <ul>
            {remote.map((p) => <li key={p.id}><ProjectRow project={p} /></li>)}
          </ul>
        </section>
      )}
    </div>
  )
}

/** Wie der Startknopf am Projekt: grüner Haken nimmt an, der Aufklapper zeigt Nein in Rot. */
export function InboxAction({ item, onInbox, compact }: { item: InboxItem; onInbox: (item: InboxItem, state: 'accepted' | 'rejected') => void; compact?: boolean }) {
  const tall = compact ? 'h-8' : 'h-9'
  return (
    <ButtonGroup className="shrink-0">
      <Button className={cn('type-body bg-ok px-3 text-black hover:bg-ok/85 focus-visible:border-transparent focus-visible:ring-0', tall)} aria-label={`Annehmen: ${item.title}`} onClick={() => onInbox(item, 'accepted')}>
        <CheckIcon />
        Annehmen
      </Button>
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button size="icon" className={cn('w-8 border-l border-l-black/25 bg-ok text-black hover:bg-ok/85', tall)} aria-label={`Weitere Optionen: ${item.title}`}>
            <ChevronDownIcon />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end" className="w-36">
          <DropdownMenuItem variant="destructive" onSelect={() => onInbox(item, 'rejected')}>Nein</DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>
    </ButtonGroup>
  )
}

/** GitHub-Vorschaubild. Im Demo fehlt der Owner, dann gilt Zorroinvader. */
function coverURL(project: Project) {
  const slug = project.id.includes('/') ? project.id : `Zorroinvader/${project.name}`
  return `https://opengraph.githubassets.com/1/${slug}`
}

function Cover({ project, compact }: { project: Project; compact?: boolean }) {
  const [failed, setFailed] = useState(false)
  const size = compact ? 'h-[72px] w-[128px]' : 'h-[120px] w-[214px]'
  // Private Repos und die kleine Startzeile: GitHub liefert dort nur eine helle Karte mit winziger Schrift.
  if (project.privat || failed || compact) {
    const owner = project.id.includes('/') ? project.id.split('/')[0] : ''
    return (
      <span className={cn('flex shrink-0 flex-col justify-center rounded-lg bg-[#0d1117] px-3', size)}>
        {owner && !compact && <span className="type-meta truncate">{owner}</span>}
        <span className={cn('truncate', compact ? 'type-body' : 'type-heading')}>{project.name}</span>
      </span>
    )
  }
  return (
    <img src={coverURL(project)} alt="" onError={() => setFailed(true)}
      className={cn('shrink-0 rounded-lg object-cover', size)} />
  )
}

function Tag({ children, className }: { children: ReactNode; className?: string }) {
  return <span className={cn('rounded-md bg-[#2b2b2b] px-2 py-0.5 text-[15px] font-normal', className)}>{children}</span>
}

const KIND_TAG: Record<string, string> = {
  termin: 'bg-[#5eb0ff]/20 text-[#5eb0ff]',
  idee: 'bg-[#ff4421]/20 text-[#ff4421]',
  aufgabe: 'bg-[#30d158]/20 text-[#30d158]',
  notiz: 'bg-[#e6c35c]/20 text-[#e6c35c]',
  vorschlag: 'bg-[#cf8df2]/20 text-[#cf8df2]',
}
export const KIND_NAME: Record<string, string> = {
  termin: 'Termin', idee: 'Idee', aufgabe: 'Aufgabe', notiz: 'Notiz', vorschlag: 'Vorschlag von Claude',
}

/** Art als farbiger Tag wie bei den Projekten. Auf der Startseite kleiner und leichter. */
export function InboxTags({ item, className, compact }: { item: InboxItem; className?: string; compact?: boolean }) {
  const kind = item.kind && KIND_NAME[item.kind] ? item.kind : ''
  if (!kind) return null
  return (
    <span className={cn('mt-2 flex flex-wrap items-center gap-2', className)}>
      <Tag className={KIND_TAG[kind]}>{KIND_NAME[kind]}</Tag>
    </span>
  )
}

/** Klare Angabe: Art, Sache, bei einem Termin das Datum. Darunter der Kontext. */
export function InboxCard({ item }: { item: InboxItem }) {
  const hint = inboxContext(item)
  const category = vorhabenOf(item)
  return (
    <div className="min-w-0 flex-1">
      <p className="type-heading truncate">{inboxHeadline(item)}</p>
      {(category || hint) && <p className="type-meta mt-2 line-clamp-2">{[category, hint].filter(Boolean).join(' · ')}</p>}
    </div>
  )
}

/**
 * Zwei Ebenen wie links: oben Titel und Annehmen, unten Art und der Pfeil zur Detailseite.
 * So sitzt rechts nicht nur eine Zeile in der Mitte der Karte.
 */
function InboxRow({ item, onInbox }: { item: InboxItem; onInbox: (item: InboxItem, state: 'accepted' | 'rejected') => void }) {
  const hint = inboxContext(item)
  const category = vorhabenOf(item)
  return (
    <div className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-4 gap-y-2 rounded-lg px-3 py-3 transition-colors duration-150 hover:bg-[#2b2b2b]/40">
      <p className="type-body">{inboxHeadline(item)}</p>
      <InboxAction item={item} onInbox={onInbox} compact />
      {hint || category ? <p className="type-meta line-clamp-2">{[category, hint].filter(Boolean).join(' · ')}</p> : <span />}
      <InboxArrow item={item} />
    </div>
  )
}

/** Pfeil rechts an der Karte, öffnet die Detailseite. */
export function InboxArrow({ item }: { item: InboxItem }) {
  return (
    <button type="button" className="flex size-6 shrink-0 items-center justify-center justify-self-end text-muted-foreground transition-colors duration-150 hover:text-foreground"
      aria-label={`Infos: ${item.title}`} onClick={() => navigate(inboxRoute(item.id))}>
      <ChevronRightIcon className="size-5" />
    </button>
  )
}

/** Eine Zeile wie this.design: Bild links, Tags, Titel → Beschreibung, Pfeil rechts. */
export function ProjectRow({ project, compact }: { project: Project; compact?: boolean }) {
  const state = macState(project)
  const last = project.commits[0]
  return (
    <div>
      <button type="button" onClick={() => navigate(projectRoute(project.id))}
        className="flex w-full items-center gap-4 rounded-lg bg-transparent p-3 text-left outline-none transition-colors duration-150 hover:bg-[#2b2b2b]/50 focus-visible:bg-[#2b2b2b]/50">
        <Cover project={project} compact={compact} />
        <span className="min-w-0 flex-1">
          <span className="flex flex-wrap gap-2">
            {project.lang && <Tag>{project.lang}</Tag>}
            <Tag>{state.outdated ? 'Nicht aktuell' : state.text}</Tag>
            {last && <Tag>{age(last.date)}</Tag>}
          </span>
          <span className={cn(compact ? 'type-body' : 'type-heading', 'mt-2 block truncate')}>
            {project.name}
            {last && <span className="font-normal text-muted-foreground"> → {commitTitle(last.text)}</span>}
          </span>
        </span>
        <ChevronRightIcon className="size-5 shrink-0 text-muted-foreground" aria-hidden />
      </button>
    </div>
  )
}

const HIT_KIND: Record<Result['kind'], string> = {
  app: 'App', project: 'Projekt', web: 'Web', page: 'Seite', inbox: 'Eingang', planer: 'Planer',
}

export function SearchHits({ results, selected, setSelected, pick, query }: {
  results: Result[]; selected: number; setSelected: (n: number) => void
  pick: (r: Result) => void; query: string
}) {
  const box = useRef<HTMLUListElement>(null)
  const [origin, setOrigin] = useState('50% 0')
  useLayoutEffect(() => {
    const field = document.querySelector('[data-search]')
    const list = box.current
    if (!field || !list) return
    const rect = field.getBoundingClientRect()
    setOrigin(originIn(list, rect.left + rect.width / 2, rect.top + rect.height / 2))
  }, [results, query])
  if (results.length === 0) return <p className="type-meta hit-in pt-2" style={{ transformOrigin: '50% 0' }}>Nichts zu „{query.trim()}“.</p>
  return (
    <ul ref={box}>
      {results.map((r, i) => (
        <li key={`${r.kind}:${r.id}`} className="hit-in" style={{ animationDelay: `${i * 40}ms`, transformOrigin: origin }}>
          <button type="button" data-row
            className={cn('flex w-full items-center gap-3 rounded-lg bg-transparent px-3 py-2.5 text-left outline-none transition-colors duration-150',
              i === selected ? 'bg-[#2b2b2b]/50' : 'hover:bg-[#2b2b2b]/50')}
            onMouseEnter={() => setSelected(i)} onClick={() => pick(r)}>
            {r.icon && <img src={r.icon} alt="" className="size-6 shrink-0 rounded-md" />}
            <span className="type-body min-w-0 flex-1 truncate">{r.title}</span>
            <span className="type-meta shrink-0">{HIT_KIND[r.kind]}</span>
          </button>
        </li>
      ))}
    </ul>
  )
}

export function pickHomeResult(r: Result, clear: () => void, onFilter?: (kind: string) => void) {
  if (r.kind === 'project') { clear(); navigate(projectRoute(r.id)); return }
  if (r.kind === 'page' && r.id.startsWith('filter:')) { clear(); onFilter?.(r.id.slice(7)); navigate('uebersicht'); return }
  if (r.kind === 'page') { clear(); navigate(r.id === 'eingang' || r.id === 'planer' ? 'themen' : r.id); return }
  if (r.kind === 'inbox') { clear(); navigate(inboxRoute(r.id)); return }
  if (r.kind === 'planer') { clear(); navigate(planerRoute(r.id)); return }
  if (isDemo) toast(r.title)
  note('start', r.title)
  openResult(r).catch((e) => toast.error(message(e)))
  clear()
}
