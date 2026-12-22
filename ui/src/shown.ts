import { useEffect, useState } from 'react'

const OUT_MS = 160

let click = { x: 0, y: 0, known: false }

function reduced() {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches
}

/** Merkt den letzten Klick, damit die Ansicht von diesem Knopf aus wachsen kann. */
export function rememberClick(x: number, y: number) {
  click = { x, y, known: true }
}

export function lastClick() {
  if (click.known) return click
  return { x: window.innerWidth / 2, y: window.innerHeight / 2, known: false }
}

/** Lage ohne CSS-Transform, sonst wandert der Startpunkt mit der laufenden Animation. */
export function originIn(el: HTMLElement, x: number, y: number) {
  let left = 0, top = 0
  let node: HTMLElement | null = el
  while (node) {
    left += node.offsetLeft - node.scrollLeft
    top += node.offsetTop - node.scrollTop
    node = node.offsetParent as HTMLElement | null
  }
  return `${Math.round(x - left)}px ${Math.round(y - top)}px`
}

if (typeof window !== 'undefined') {
  window.addEventListener('pointerdown', (e) => rememberClick(e.clientX, e.clientY), true)
}

/** Hält die alte Ansicht kurz, damit die neue aus dem angeklickten Knopf wachsen kann. */
export function useShown(value: string) {
  const [shown, setShown] = useState(value)
  const [leaving, setLeaving] = useState(false)
  useEffect(() => {
    if (value === shown) { setLeaving(false); return }
    if (reduced()) { setShown(value); setLeaving(false); return }
    setLeaving(true)
    const t = window.setTimeout(() => { setShown(value); setLeaving(false) }, OUT_MS)
    return () => clearTimeout(t)
  }, [value, shown])
  return { shown, leaving }
}
