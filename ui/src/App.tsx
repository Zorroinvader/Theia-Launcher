import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { FolderIcon, GlobeIcon, PlusIcon } from 'lucide-react'
import { toast, useSonner } from 'sonner'
import { Button } from '@/components/ui/button'
import { Command, CommandDialog, CommandGroup, CommandInput, CommandItem, CommandList, CommandShortcut } from '@/components/ui/command'
import { Input } from '@/components/ui/input'
import { Toaster } from '@/components/ui/sonner'
import { TooltipProvider } from '@/components/ui/tooltip'
import { AppsPage } from '@/components/apps-page'
import { Header } from '@/components/header'
import { InboxArrow, InboxCard, pickHomeResult, ProjectList, SearchHits } from '@/components/home'
import { InboxDetail } from '@/components/inbox-page'
import { LagePage, ThemaPage, ThemenPage } from '@/components/lage'
import { PlanerDetail, PlanerPage } from '@/components/planer-page'
import { NewProject } from '@/components/new-project'
import { AsciiSmile } from '@/components/ascii-smile'
import { start } from '@/components/project-row'
import { looksLikeAsk, quickIntent } from '@/intent'
import { ask, decideInbox, groupByVorhaben, hide, isDemo, listInbox, listInboxCache, listPlaner, listPlanerCache, message, note, openResult, reloadRepos, search, useTheiaState, type AskReply, type InboxItem, type InboxLink, type Project, type Result } from '@/theia'
import { currentRoute, inboxRoute, navigate, planerRoute, projectRoute, themaName, themaRoute, useRoute } from '@/route'
import { lastClick, originIn, useShown } from '@/shown'

const SOURCES = [
  { from: 'Notiz, 11. Oktober', title: 'Wohnung, Pro und Contra' },
  { from: 'Sprachmemo, 18. Oktober', title: 'Nach der Besichtigung' },
  { from: 'Tagesjournal, 25. Oktober', title: 'Sonntagabend' },
]
const PAGES = ['uebersicht', 'themen', 'projekte', 'planer', 'neu', 'apps', 'archiv', 'eingang'] as const
const KIND = { app: 'App', project: 'Projekt', web: 'Web', page: 'Seite', inbox: 'Thema', planer: 'Planer' }

/** Ein Klick auf die Meldung schließt sie. Knöpfe wie Rückgängig bleiben eigene Aktionen. */
function ToastClickAway() {
  const { toasts } = useSonner()
  useEffect(() => {
    const away = (event: MouseEvent) => {
      const target = event.target
      if (!(target instanceof Element) || target.closest('button')) return
      const item = target.closest<HTMLElement>('[data-sonner-toast]')
      if (!item) return
      const current = toasts[Number(item.dataset.index)]
      if (current) toast.dismiss(current.id)
    }
    addEventListener('click', away)
    return () => removeEventListener('click', away)
  }, [toasts])
  return null
}

function pickResult(r: Result, close?: () => void) {
  close?.()
  if (r.kind === 'project') { navigate(projectRoute(r.id)); return }
  if (r.kind === 'page' && r.id.startsWith('filter:')) { navigate('uebersicht'); return }
  if (r.kind === 'page') { navigate(r.id === 'eingang' || r.id === 'planer' ? 'themen' : r.id); return }
  if (r.kind === 'inbox') { navigate(inboxRoute(r.id)); return }
  if (r.kind === 'planer') { navigate(planerRoute(r.id)); return }
  if (isDemo) toast(r.title)
  openResult(r).catch((e) => toast.error(message(e)))
}

/** Suche als Dialog, wenn man nicht schon auf der Startseite im Feld steht. */
function Search({ open, setOpen, text, setText, onAsk }: { open: boolean; setOpen: (open: boolean) => void; text: string; setText: (text: string) => void; onAsk: (text: string) => void }) {
  const [results, setResults] = useState<Result[]>([])
  const [selected, setSelected] = useState('')
  const key = (r: Result) => `${r.kind}:${r.id}`
  useEffect(() => {
    if (!open) return
    let active = true
    search(text).then((r) => { if (active) { setResults(r); setSelected(r[0] ? key(r[0]) : '') } })
    return () => { active = false }
  }, [open, text])
  return (
    <CommandDialog open={open} onOpenChange={setOpen} title="Suchen" description="Projekte und Apps suchen" className="sm:max-w-xl">
      <Command shouldFilter={false} value={selected} onValueChange={setSelected}>
        <CommandInput placeholder="Suchen oder fragen …" value={text} onValueChange={setText}
          onKeyDown={(e) => { if (e.key === 'Enter' && looksLikeAsk(text)) { e.preventDefault(); onAsk(text); setOpen(false) } }} />
        <CommandList className="max-h-96">
          {results.length > 0 && (
            <CommandGroup>
              {results.map((r) => (
                <CommandItem key={key(r)} value={key(r)} onSelect={() => pickResult(r, () => setOpen(false))} className="h-9 data-selected:bg-primary! data-selected:text-primary-foreground! data-selected:*:[svg]:text-primary-foreground!">
                  {r.icon ? <img src={r.icon} alt="" className="size-6" /> : r.kind === 'web' ? <GlobeIcon className="mx-1" />
                    : r.kind === 'page' ? <PlusIcon className="mx-1" />
                    : <FolderIcon className="mx-1" />}
                  <span className="truncate">{r.title}</span>
                  <CommandShortcut className="tracking-normal group-data-selected/command-item:text-primary-foreground!">{KIND[r.kind]}</CommandShortcut>
                </CommandItem>
              ))}
            </CommandGroup>
          )}
        </CommandList>
      </Command>
    </CommandDialog>
  )
}

/** Archiv und Eingang brauchen Gaia. In Theia steht das offen da, Beispiele gibt es nur im Browser. */
function ComingSoon({ title, text }: { title: string; text: string }) {
  return (
    <div className="max-w-md">
      <h1 className="type-heading">{title} kommt mit Gaia</h1>
      <p className="type-meta mt-2">{text}</p>
    </div>
  )
}

function Archive() {
  return (
    <div>
      <h1 className="type-title mb-6">Archiv</h1>
      <form className="flex gap-2" onSubmit={(e) => { e.preventDefault(); toast('Im Mockup gibt es nur diese eine Antwort') }}>
        <Input aria-label="Frage ans Archiv" defaultValue="Was habe ich im Oktober über die Wohnung entschieden?" />
        <Button>Fragen</Button>
      </form>
      <p className="type-body mt-6 max-w-[65ch]">
        Du hast dich entschieden, in der jetzigen Wohnung zu bleiben und erst im Frühjahr wieder zu suchen. Der Grund war die Lage.
      </p>
      <h2 className="type-section mt-8 mb-2">Quellen</h2>
      <ul>
        {SOURCES.map((s) => <li key={s.title} className="type-body flex h-8 items-center justify-between"><span>{s.title}</span><span className="type-meta">{s.from}</span></li>)}
      </ul>
      <p className="type-meta mt-6">Beispiel, das Archiv gibt es noch nicht.</p>
    </div>
  )
}

function Inbox({ items, remove }: { items: InboxItem[]; remove: (item: InboxItem, state: 'accepted' | 'rejected') => void }) {
  const { groups, loose } = groupByVorhaben(items)
  const row = (n: InboxItem) => (
    <li key={n.id} className="flex flex-wrap items-center gap-2 py-2.5">
      <InboxCard item={n} />
      <Button size="sm" variant="secondary" onClick={() => remove(n, 'accepted')}>{n.action}</Button>
      <Button size="sm" variant="ghost" onClick={() => remove(n, 'rejected')}>Verwerfen</Button>
      <InboxArrow item={n} />
    </li>
  )
  return (
    <div>
      <h1 className="type-title mb-6">Aktuelle Themen</h1>
      {items.length === 0 && <p className="type-meta">Alles erledigt.</p>}
      {groups.map((group) => (
        <section key={group.name} className="mb-8">
          <h2 className="type-heading mb-2">{group.name}</h2>
          <ul className="divide-y border-y">{group.items.map(row)}</ul>
        </section>
      ))}
      {loose.length > 0 && <ul className="divide-y border-y">{loose.map(row)}</ul>}
      {isDemo && <p className="type-meta mt-6">Beispiele, die Quellen gibt es noch nicht.</p>}
    </div>
  )
}

export function App() {
  const route = useRoute()
  const { projects, loading, message: problem } = useTheiaState()
  const [inbox, setInbox] = useState<InboxItem[]>([])
  const [planer, setPlaner] = useState<InboxItem[]>([])
  const [planerLoading, setPlanerLoading] = useState(!isDemo)
  const [inboxLink, setInboxLink] = useState<InboxLink>(isDemo ? 'live' : 'loading')
  const [searching, setSearching] = useState(false)
  const [query, setQuery] = useState('')
  const [homeQuery, setHomeQuery] = useState('')
  const [homeResults, setHomeResults] = useState<Result[]>([])
  const [homeSelected, setHomeSelected] = useState(0)
  const [asking, setAsking] = useState(false)
  const [reply, setReply] = useState('')
  const [filter, setFilter] = useState('')
  const homeSearching = !!homeQuery.trim()
  const openSearch = (text = '') => { setQuery(text); setSearching(true) }
  useEffect(() => { document.documentElement.classList.remove('dark') }, [])
  useEffect(() => { if (problem) toast.error(problem) }, [problem])
  useEffect(() => {
    let active = true
    search(homeQuery).then((r) => {
      if (!active) return
      const intent = quickIntent(homeQuery, projects, inbox)
      const lead: Result[] = intent?.navigate || intent?.filter || intent?.reload
        ? [{ kind: 'page', id: intent.filter ? `filter:${intent.filter}` : intent.reload ? 'reload' : (intent.navigate ?? 'uebersicht'), title: intent.reply }]
        : []
      const seen = new Set(lead.map((x) => `${x.kind}:${x.id}`))
      setHomeResults([...lead, ...r.filter((x) => !seen.has(`${x.kind}:${x.id}`))])
      setHomeSelected(0)
    })
    return () => { active = false }
  }, [homeQuery, projects, inbox])
  const inboxFresh = useRef(false)
  const planerFresh = useRef(false)
  const refreshInbox = (withRepos = false) => {
    setInboxLink('loading')
    const started = Date.now()
    const inbox = listInbox()
    // Der grüne Punkt hält die Repo-Infos mit aktuell. Annehmen lädt nur den Eingang.
    const repos = withRepos ? reloadRepos().catch((e) => { if (!isDemo) toast.error(message(e)) }) : Promise.resolve()
    Promise.all([inbox, repos]).then(async ([items]) => {
      // Kurze Anfragen sonst unsichtbar: der Kreisel bleibt mindestens einen Moment stehen.
      const wait = 400 - (Date.now() - started)
      if (wait > 0) await new Promise((resolve) => window.setTimeout(resolve, wait))
      inboxFresh.current = true
      setInbox(items)
      setInboxLink('live')
    }).catch(async (e) => {
      setInboxLink('error')
      if (!isDemo) toast.error(message(e))
      const cached = await listInboxCache().catch(() => [] as InboxItem[])
      if (!inboxFresh.current && cached.length) setInbox(cached)
    })
  }
  const refreshPlaner = () => {
    if (!isDemo) setPlanerLoading(true)
    listPlaner().then((items) => { planerFresh.current = true; setPlaner(items); setPlanerLoading(false) })
      .catch(async (e) => {
        setPlanerLoading(false)
        if (!isDemo) toast.error(message(e))
        const cached = await listPlanerCache().catch(() => [] as InboxItem[])
        if (!planerFresh.current && cached.length) setPlaner(cached)
      })
  }
  useEffect(() => {
    if (!isDemo) {
      listInboxCache().then((items) => { if (!inboxFresh.current && items.length) setInbox(items) }).catch(() => {})
      listPlanerCache().then((items) => { if (!planerFresh.current && items.length) setPlaner(items) }).catch(() => {})
    }
    refreshInbox()
    refreshPlaner()
  }, [])
  useEffect(() => {
    if (route === first.current) return
    note('seite', route)
  }, [route])
  useEffect(() => {
    const q = homeQuery.trim()
    if (!q) return
    const wait = window.setTimeout(() => note('suche', q), 700)
    return () => window.clearTimeout(wait)
  }, [homeQuery])
  const { shown, leaving } = useShown(route)
  const view = useRef<HTMLDivElement>(null)
  const first = useRef(route)
  const [live, setLive] = useState(false)
  const [origin, setOrigin] = useState('50% 50%')
  useLayoutEffect(() => {
    const el = view.current
    const point = lastClick()
    if (!el) return
    const next = originIn(el, point.x, point.y)
    el.style.transformOrigin = next
    setOrigin(next)
  }, [route, shown, leaving])
  useEffect(() => { if (route !== first.current) setLive(true) }, [route])
  const project = projects.find((p) => shown === projectRoute(p.id))
  const inboxItem = inbox.find((n) => shown === inboxRoute(n.id))
  const planerItem = planer.find((n) => shown === planerRoute(n.id))
  const thema = themaName(shown)
  const page = (PAGES as readonly string[]).includes(shown) ? shown : project ? 'projekt' : inboxItem ? 'eingang-detail' : planerItem ? 'planer-detail' : thema ? 'thema' : 'uebersicht'
  const home = page === 'uebersicht'
  const searchOpen = useRef(searching)
  searchOpen.current = searching
  const current = useRef(project)
  current.current = project
  const list = useRef(projects)
  list.current = projects
  const applyRef = useRef<(answer: AskReply) => void>(() => {})
  const filterNow = useRef(filter)
  filterNow.current = filter
  const inboxNow = useRef(inbox)
  inboxNow.current = inbox
  const planerNow = useRef(planer)
  planerNow.current = planer
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const command = e.metaKey || e.ctrlKey
      if (e.key === 'k' && command) { e.preventDefault(); if (searchOpen.current) setSearching(false); else openSearch(); return }
      if (e.defaultPrevented || searchOpen.current || document.querySelector('[role=menu],[role=dialog]')) return
      if (e.key === 'Escape') {
        const r = currentRoute()
        if (r === 'uebersicht') {
          const field = document.querySelector<HTMLInputElement>('[data-search]')
          if (field?.value) { setHomeQuery(''); return }
          if (filterNow.current) { setFilter(''); setReply(''); return }
          hide()
        } else if (r.startsWith('planer-')) {
          const item = planerNow.current.find((n) => planerRoute(n.id) === r)
          navigate(item?.vorhaben ? themaRoute(item.vorhaben) : 'themen')
        } else if (r.startsWith('eingang-')) {
          const item = inboxNow.current.find((n) => inboxRoute(n.id) === r)
          navigate(item?.vorhaben ? themaRoute(item.vorhaben) : 'themen')
        } else if (r.startsWith('thema-')) navigate('themen')
        else if (r === 'themen') navigate('uebersicht')
        else if (r.startsWith('projekt-')) navigate('projekte')
        else navigate('uebersicht')
        return
      }
      const typing = (e.target as Element).closest?.('input,textarea')
      const project = current.current
      // Auf der Projektseite wechseln Pfeiltasten das Projekt in der linken Liste.
      if (project && (e.key === 'ArrowDown' || e.key === 'ArrowUp') && !typing) {
        const ordered = [...list.current.filter((p) => p.sync !== 'remote'), ...list.current.filter((p) => p.sync === 'remote')]
        const i = ordered.findIndex((p) => p.id === project.id)
        const next = ordered[e.key === 'ArrowDown' ? i + 1 : i - 1]
        if (next) { e.preventDefault(); navigate(projectRoute(next.id)) }
        return
      }
      if (e.key === 'Enter' && !typing && project && !project.busy && !(e.target as Element).closest?.('button,a')) { e.preventDefault(); start(project); return }
      if (command || e.altKey || e.key.length !== 1 || e.key === ' ' || typing) return
      e.preventDefault()
      setHomeQuery(e.key)
      navigate('uebersicht')
      document.querySelector<HTMLElement>('[data-search]')?.focus({ preventScroll: true })
    }
    const noMenu = (e: Event) => { if (!isDemo) e.preventDefault() }
    const resetScroll = () => {
      scrollTo(0, 0)
      document.querySelectorAll<HTMLElement>('[data-scroll]').forEach((el) => { el.scrollTop = 0; el.scrollLeft = 0 })
      window.dispatchEvent(new Event('theia-reset-scroll'))
    }
    // WKWebView stellt die alte Scrollposition oft erst nach dem Einblenden wieder her.
    const resetScrollSoon = () => {
      resetScroll()
      requestAnimationFrame(() => { resetScroll(); requestAnimationFrame(resetScroll) })
      window.setTimeout(resetScroll, 50)
    }
    const focusFirst = () => {
      const field = document.querySelector<HTMLElement>('[data-search]')
      if (field) { field.focus({ preventScroll: true }); return }
      document.querySelector<HTMLElement>('[data-start]')?.focus({ preventScroll: true })
    }
    window.theiaHidden = () => { setSearching(false); setQuery(''); setHomeQuery(''); setFilter(''); setReply(''); setAsking(false); toast.dismiss(); navigate('uebersicht'); resetScrollSoon() }
    window.theiaRemote = (json) => applyRef.current(JSON.parse(json))
    window.theiaShown = () => { resetScrollSoon(); focusFirst(); resetScrollSoon(); refreshInbox(); refreshPlaner() }
    addEventListener('keydown', onKey)
    addEventListener('contextmenu', noMenu)
    return () => { removeEventListener('keydown', onKey); removeEventListener('contextmenu', noMenu) }
  }, [])
  useEffect(() => {
    scrollTo(0, 0)
    document.querySelectorAll<HTMLElement>('[data-scroll]').forEach((el) => { el.scrollTop = 0; el.scrollLeft = 0 })
    if (home && !leaving) document.querySelector<HTMLElement>('[data-search]')?.focus({ preventScroll: true })
  }, [shown, home, leaving])

  const applyAsk = (answer: AskReply) => {
    setAsking(false)
    setReply(answer.navigate && answer.navigate !== 'uebersicht' ? '' : answer.reply)
    if (answer.filter !== undefined) setFilter(answer.filter)
    if (answer.reload) { refreshInbox(); refreshPlaner() }
    if (answer.navigate) navigate(answer.navigate)
    if (answer.results?.length && !answer.navigate && answer.filter === undefined) {
      setHomeResults(answer.results)
      setHomeSelected(0)
      return
    }
    setHomeQuery('')
  }
  applyRef.current = applyAsk
  const runAsk = (text = homeQuery) => {
    const q = text.trim()
    if (!q || asking) return
    setAsking(true)
    setReply('')
    note('frage', q)
    ask(q).then(applyAsk).catch((e) => { setAsking(false); toast.error(message(e)) })
  }

  const finish = (item: InboxItem) => {
    const before = planer
    setPlaner(planer.filter((n) => n.id !== item.id))
    if (route === planerRoute(item.id)) navigate(item.vorhaben ? themaRoute(item.vorhaben) : 'themen')
    note('abhaken', item.title)
    decideInbox(item, 'done').then(() => refreshPlaner()).catch((e) => { setPlaner(before); toast.error(message(e)) })
    toast('Abgehakt', {
      description: item.title,
      action: { label: 'Rückgängig', onClick: () => { setPlaner(before); decideInbox(item, 'accepted').then(() => refreshPlaner()).catch((e) => toast.error(message(e))) } },
    })
  }

  const remove = (item: InboxItem, state: 'accepted' | 'rejected') => {
    const before = inbox
    setInbox(inbox.filter((n) => n.id !== item.id))
    if (route === inboxRoute(item.id)) navigate(item.vorhaben ? themaRoute(item.vorhaben) : 'themen')
    note(state === 'accepted' ? 'annehmen' : 'nein', item.title)
    if (state === 'accepted') setPlaner((old) => [item, ...old.filter((n) => n.id !== item.id)])
    decideInbox(item, state).then(() => { refreshInbox(); refreshPlaner() }).catch((e) => { setInbox(before); refreshInbox(); refreshPlaner(); toast.error(message(e)) })
    toast(state === 'accepted' ? item.action : 'Abgelehnt', {
      description: item.title,
      action: { label: 'Rückgängig', onClick: () => { setInbox(before); setPlaner((old) => old.filter((n) => n.id !== item.id)); decideInbox(item, 'open').then(() => { refreshInbox(); refreshPlaner() }).catch((e) => toast.error(message(e))) } },
    })
  }

  return (
    <TooltipProvider>
      <div className="relative flex h-screen flex-col bg-transparent">
        <AsciiSmile />
        <Header query={homeQuery} setQuery={setHomeQuery} inboxLink={inboxLink} onRefresh={() => { refreshInbox(true); refreshPlaner() }}
          searching={homeSearching} asking={asking} results={homeResults} selected={homeSelected} setSelected={setHomeSelected}
          pickResult={(r) => {
            if (r.id === 'reload') { runAsk(); return }
            pickHomeResult(r, () => { setHomeQuery(''); setReply('') }, setFilter)
          }} askQuery={() => runAsk()} />
        {/* Innen-Seiten scrollen unter dem Kopf, nicht darunter durch. */}
        <div data-scroll="" className={`mt-24 min-h-0 flex-1 px-8 pb-10 ${leaving ? 'overflow-visible' : 'overflow-auto'}`}>
          <div ref={view} key={shown} style={{ transformOrigin: origin }}
            className={`${live ? (leaving ? 'view-shrink' : 'view-grow') : ''} h-full`}>
            {page === 'neu' ? <NewProject />
              : page === 'apps' ? <AppsPage />
              : page === 'archiv' ? (isDemo ? <Archive /> : <ComingSoon title="Das Archiv" text="Hier stellst du später Fragen an deine Notizen, Sprachmemos und dein Journal." />)
              : page === 'planer' ? <PlanerPage items={planer} loading={planerLoading} onDone={finish} />
              : page === 'planer-detail' && planerItem ? <PlanerDetail item={planerItem} onDone={finish} />
              : page === 'eingang' ? <Inbox items={filter ? inbox.filter((n) => n.kind === filter) : inbox} remove={remove} />
              : page === 'eingang-detail' && inboxItem ? <InboxDetail item={inboxItem} onInbox={remove} />
              : page === 'themen' ? <ThemenPage inbox={inbox} planer={planer} />
              : page === 'thema' && thema ? <ThemaPage name={thema} inbox={inbox} planer={planer} onInbox={remove} onDone={finish} />
              : page === 'projekte' || project ? <ProjectList projects={projects} loading={loading} expanded={project} />
              : homeSearching ? (
                <div className="w-full">
                  {asking && <p className="type-meta">Einen Moment …</p>}
                  {!asking && <SearchHits results={homeResults} selected={homeSelected} setSelected={setHomeSelected} pick={(r) => {
                    if (r.id === 'reload') { runAsk(); return }
                    pickHomeResult(r, () => { setHomeQuery(''); setReply('') }, setFilter)
                  }} query={homeQuery} />}
                </div>
              ) : (
                <div>
                  {asking && <p className="type-meta mb-4">Einen Moment …</p>}
                  {!asking && reply && !filter && <p className="type-meta mb-4">{reply}</p>}
                  {filter && <ThemenPage inbox={inbox.filter((n) => n.kind === filter)} planer={planer} />}
                  {!filter && <LagePage inbox={inbox} planer={planer} projects={projects} loading={loading} />}
                </div>
              )}
          </div>
        </div>
      </div>
      <Search open={searching} setOpen={setSearching} text={query} setText={setQuery} onAsk={(text) => { setHomeQuery(text); navigate('uebersicht'); runAsk(text) }} />
      <ToastClickAway />
      <Toaster theme="dark" />
    </TooltipProvider>
  )
}
