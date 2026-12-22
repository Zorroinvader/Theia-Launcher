import { useSyncExternalStore } from 'react'
import { isDemo } from './theia'

/*
 * Im Browser steht die Ansicht in der Adresse, damit Zurück und Lesezeichen gehen.
 * In Theia nicht: WKWebView fragt bei jeder Adressänderung erst nach, schnell aufeinanderfolgende Wechsel gehen dabei verloren.
 */
const fromHash = () => decodeURIComponent(location.hash.slice(1)) || 'uebersicht'
let route = isDemo ? fromHash() : 'uebersicht'
const listeners = new Set<() => void>()
function set(next: string) {
  route = next
  listeners.forEach((l) => l())
}

export const projectRoute = (id: string) => `projekt-${id}`
export const inboxRoute = (id: string) => `eingang-${id}`
export const planerRoute = (id: string) => `planer-${id}`
export const themaRoute = (name: string) => `thema-${encodeURIComponent(name)}`
export const themaName = (route: string) => route.startsWith('thema-') ? decodeURIComponent(route.slice(6)) : ''
export const href = (to: string) => `#${encodeURIComponent(to)}`
export const currentRoute = () => route

export function navigate(to: string) {
  if (isDemo) location.hash = encodeURIComponent(to)
  else set(to)
}
export const useRoute = () => useSyncExternalStore((l) => { listeners.add(l); return () => listeners.delete(l) }, currentRoute)

if (isDemo) addEventListener('hashchange', () => set(fromHash()))
else addEventListener('click', (e) => {
  const link = (e.target as Element).closest<HTMLAnchorElement>('a[href^="#"]')
  if (!link) return
  e.preventDefault()
  set(decodeURIComponent(link.hash.slice(1)))
})
