import { ChevronDownIcon, Loader2Icon } from 'lucide-react'
import { toast } from 'sonner'
import { Button } from '@/components/ui/button'
import { ButtonGroup } from '@/components/ui/button-group'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from '@/components/ui/dropdown-menu'
import { CommitTree } from '@/components/commit-tree'
import { Skeleton } from '@/components/ui/skeleton'
import { isDemo, launch, macState, message, showInFinder, showOnGitHub, useHistory, useNotes, type Project } from '@/theia'
import { cn } from '@/lib/utils'
import { href, projectRoute } from '@/route'

/** Name und Start bleiben oben. Darunter Infos, Todos aus ##todos, dann die Git-History. */
export function ProjectDetail({ project }: { project: Project }) {
  const state = macState(project)
  const notes = useNotes(project)
  const { history, error } = useHistory(project)
  const run = (label: string, action: () => Promise<unknown>) => {
    if (isDemo) toast(label, { description: project.name })
    action().catch((e) => toast.error(message(e), { description: project.name }))
  }
  return (
    <div>
      <header className="flex flex-wrap items-center gap-4">
        <div className="min-w-48 flex-1">
          <h3 className="type-title break-words">{project.name}</h3>
        </div>
        <ButtonGroup>
          <Button data-start disabled={project.busy} className="type-body h-10 px-5 focus-visible:border-transparent focus-visible:ring-0" onClick={() => run(state.action, () => launch(project, 'standard', state.update))}>
            {project.busy && <Loader2Icon className="animate-spin" />}
            {project.busy ? 'Wird geladen …' : state.action}
          </Button>
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button size="icon" disabled={project.busy} className="h-10 w-9 border-l border-l-primary-foreground/25" aria-label="Weitere Startoptionen"><ChevronDownIcon /></Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="w-56">
              {state.update && (
                <>
                  <DropdownMenuItem onSelect={() => run('Launch ohne Update', () => launch(project))}>Launch ohne Update</DropdownMenuItem>
                  <DropdownMenuSeparator />
                </>
              )}
              <DropdownMenuItem onSelect={() => run('In VS Code öffnen', () => launch(project, 'vscode'))}>In VS Code öffnen</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => run('In Grok Build öffnen', () => launch(project, 'grok'))}>In Grok Build öffnen</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => run('In Xcode öffnen', () => launch(project, 'xcode'))}>In Xcode öffnen</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => run('Claude Code starten', () => launch(project, 'claude'))}>Claude Code starten</DropdownMenuItem>
              {state.local && <DropdownMenuItem onSelect={() => run('Im Finder zeigen', () => showInFinder(project))}>Im Finder zeigen</DropdownMenuItem>}
              <DropdownMenuSeparator />
              <DropdownMenuItem onSelect={() => run('Auf GitHub ansehen', () => showOnGitHub(project))}>Auf GitHub ansehen</DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        </ButtonGroup>
      </header>
      <div className="mt-4 max-w-[65ch]">
        {notes?.about && <p className="type-body">{notes.about}</p>}
        <p className={cn('type-meta', notes?.about && 'mt-2', state.outdated && 'text-brand')}>{state.text}</p>
      </div>
      <section className="mt-8">
        <h4 className="type-heading mb-2">Todos</h4>
        {!notes ? <p className="type-meta">Todos werden gelesen …</p>
          : notes.todos.length === 0 ? <p className="type-meta">Keine Todos in ##todos.</p>
          : (
            <ul className="grid gap-2">
              {notes.todos.map((todo) => <li key={todo} className="type-body">{todo}</li>)}
            </ul>
          )}
      </section>
      <section className="mt-8">
        <h4 className="type-heading mb-2">Verlauf</h4>
        {error ? <p className="type-meta">Commits nicht lesbar: {error}</p>
          : !history ? <div className="grid gap-4" aria-label="Wird geladen">{[0, 1, 2].map((i) => <Skeleton key={i} className="h-8" />)}</div>
          : history.trunk.length ? <CommitTree history={history} />
          : <p className="type-meta">Noch keine Commits.</p>}
      </section>
      {isDemo && state.local && project.name !== 'Theia' && !!history?.trunk.length && (
        <p className="type-meta mt-6">
          Die Commits auf dem Stamm sind echt, die Stände von Mac und Windows-PC sind Beispiele. Windows kommt später über IRIS.
        </p>
      )}
    </div>
  )
}

/** Links die Projekte, rechts Name, Start und Git-Baum. */
export function ProjectPage({ project, projects }: { project: Project; projects: Project[] }) {
  const local = projects.filter((p) => macState(p).local)
  const remote = projects.filter((p) => !macState(p).local)
  const item = (p: Project) => (
    <li key={p.id}>
      <a data-row href={href(projectRoute(p.id))}
        className={cn('type-body block truncate rounded-md px-3 py-1.5 outline-none hover:bg-foreground/5',
          p.id === project.id && 'bg-foreground/8',
          macState(p).outdated && 'text-brand')}>
        {p.name}
      </a>
    </li>
  )
  return (
    <div className="flex min-h-screen">
      <aside className="flex w-56 shrink-0 flex-col border-r border-border/60 px-3 py-6">
        <a href="#uebersicht" className="type-body mb-5 px-3 text-muted-foreground hover:text-foreground">Theia</a>
        <nav className="min-h-0 flex-1 overflow-auto">
          {local.length > 0 && <ul className="grid gap-0.5">{local.map(item)}</ul>}
          {remote.length > 0 && (
            <>
              <p className="mt-6 mb-1 px-3 text-xs text-muted-foreground">andere</p>
              <ul className="grid gap-0.5">{remote.map(item)}</ul>
            </>
          )}
        </nav>
        <a href="#neu" className="type-body mt-4 px-3 text-muted-foreground hover:text-foreground">Neues Projekt</a>
      </aside>
      <div className="min-w-0 flex-1 overflow-auto px-8 py-8 md:px-12">
        <ProjectDetail project={project} />
      </div>
    </div>
  )
}
