import { useState } from 'react'
import { toast } from 'sonner'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { createProject, isDemo, message } from '@/theia'
import { navigate, projectRoute } from '@/route'

const NAME = /^[A-Za-z0-9._-]+$/

/** Legt ein GitHub-Repo an und klont es nach ~/Projects/repos. Im Browser bleibt es bei der Vorschau. */
export function NewProject() {
  const [name, setName] = useState('')
  const [privat, setPrivat] = useState(true)
  const [busy, setBusy] = useState(false)
  const submit = async (e: React.FormEvent) => {
    e.preventDefault()
    const clean = name.trim()
    if (!NAME.test(clean)) { toast.error('Name: nur Buchstaben, Zahlen, Punkt, Strich und Unterstrich'); return }
    setBusy(true)
    try {
      const id = await createProject(clean, privat)
      if (isDemo) toast('Angelegt', { description: clean })
      navigate(projectRoute(id))
    } catch (err) {
      toast.error(message(err), { description: clean })
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="max-w-md">
      <h1 className="type-title">Neues Projekt</h1>
      <form className="mt-8 grid gap-4" onSubmit={submit}>
        <label className="grid gap-2">
          <span className="type-meta">Name</span>
          <Input autoFocus aria-label="Projektname" value={name} onChange={(e) => setName(e.target.value)} placeholder="mein-projekt" className="type-body h-10" />
        </label>
        <div className="flex gap-4">
          <button type="button" aria-pressed={privat} onClick={() => setPrivat(true)}
            className={`inline-flex min-h-6 min-w-6 items-center px-1 ${privat ? 'text-foreground underline underline-offset-4' : 'text-muted-foreground hover:text-foreground'}`}>Privat</button>
          <button type="button" aria-pressed={!privat} onClick={() => setPrivat(false)}
            className={`inline-flex min-h-6 min-w-6 items-center px-1 ${!privat ? 'text-foreground underline underline-offset-4' : 'text-muted-foreground hover:text-foreground'}`}>Öffentlich</button>
        </div>
        <div>
          <Button disabled={busy || !name.trim()} className="type-body h-10 px-5">{busy ? 'Wird angelegt …' : 'Anlegen'}</Button>
        </div>
      </form>
      {isDemo && <p className="type-meta mt-6">Im Browser wird nichts auf GitHub angelegt.</p>}
    </div>
  )
}
