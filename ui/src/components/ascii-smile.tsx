import { useEffect, useRef } from 'react'

type Mood = 'wach' | 'zwinker' | 'stern' | 'nicker' | 'schlaf' | 'weg'

const ZZZ = ['', 'z', 'zZ', 'zZz', ' zZ', '  z']

const OTHER: Mood[] = ['zwinker', 'stern', 'nicker', 'schlaf', 'weg']

/**
 * Nächste Stimmung, immer eine andere als jetzt.
 * Nach einer anderen Stimmung zu zwei Dritteln wieder normal, damit das normale Gesicht etwa 40 % der Zeit da ist.
 */
const pickMood = (prev: Mood): Mood => {
  if (prev === 'wach') return OTHER[Math.floor(Math.random() * OTHER.length)]
  if (Math.random() < 2 / 3) return 'wach'
  const rest = OTHER.filter((mood) => mood !== prev)
  return rest[Math.floor(Math.random() * rest.length)]
}

/** Jeder Zustand hält mindestens fünf und höchstens zehn Sekunden. */
const holdMood = () => 5000 + Math.random() * 5000

/** Ein kleines IRIS-Gesicht oben links. Die Augen wandern leicht zur Maus. */
export function AsciiSmile() {
  const face = useRef<HTMLPreElement>(null)
  useEffect(() => {
    const el = face.current
    if (!el) return
    const eyes = () => [...el.querySelectorAll<HTMLElement>('[data-eye]')]
    const zzz = () => el.querySelector<HTMLElement>('[data-zzz]')
    const body = () => el.querySelector<HTMLElement>('[data-face]')
    const mouth = () => el.querySelector<HTMLElement>('[data-mouth]')
    const show = (a: string, b: string) => {
      const [left, right] = eyes()
      if (left) left.textContent = a
      if (right) right.textContent = b
    }
    const sulk = () => {
      show('•', '•')
      if (mouth()) mouth()!.textContent = '︵'
    }
    const cheer = () => {
      if (mouth() && mood === 'wach') mouth()!.textContent = '_'
    }
    /** Immer klein oben links im Kopf. Auf anderen Seiten sitzt es dort ebenfalls. */
    const measure = () => {
      const part = body()
      const header = document.querySelector('header')
      if (!part || !header) return
      const search = document.querySelector('[data-search]')?.closest('label')
      const shown = el.style.fontSize
      perched = !search
      const head = header.getBoundingClientRect()
      el.style.fontSize = '28px'
      targetSize = 28
      targetX = Math.round(head.left + 32)
      targetY = Math.round(head.top + head.height / 2 - el.offsetHeight / 2)
      el.style.fontSize = shown
    }
    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    let tx = 0, ty = 0
    let x = 0, y = 0
    let baseX = 0, baseY = 0
    let targetX = 0, targetY = 0
    let fontSize = 28
    let targetSize = 28
    let perched = false
    let raf = 0
    let glitchUntil = 0
    let nextGlitch = performance.now() + 1600
    let mood: Mood = 'wach'
    let moodUntil = performance.now() + holdMood()
    const applyMood = (next: Mood) => {
      if (next === 'wach') show('•', '•')
      if (next === 'zwinker') show('-', '*')
      if (next === 'stern') show('*', '*')
      if (next === 'nicker' || next === 'schlaf') show('-', '-')
      if (next === 'weg') show('•', '•')
      if (next !== 'nicker' && next !== 'schlaf' && zzz()) zzz()!.textContent = ''
    }
    const wake = (now = performance.now()) => {
      mood = 'wach'
      moodUntil = now + holdMood()
      applyMood('wach')
    }
    /** Nächste Stimmung: spätestens nach zehn Sekunden, das normale Gesicht etwa 40 % der Zeit. */
    const shiftMood = (now: number) => {
      const prev = mood
      mood = pickMood(prev)
      moodUntil = now + holdMood()
      applyMood(mood)
    }
    const tick = (now: number) => {
      measure()
      if (perched) {
        if (mood !== 'wach') wake(now)
        sulk()
      } else {
        if (now >= moodUntil) shiftMood(now)
        if (mood === 'wach') cheer()
      }
      const ease = reduced ? 1 : 0.12
      fontSize += (targetSize - fontSize) * ease
      baseX += (targetX - baseX) * ease
      baseY += (targetY - baseY) * ease
      el.style.fontSize = `${Math.round(fontSize)}px`
      const tracking = !perched && (mood === 'wach' || mood === 'stern')
      const lookY = perched ? 3 : 0
      x += ((tracking ? tx : 0) - x) * ease
      y += ((tracking && !perched ? ty : 0) + lookY - y) * ease
      for (const eye of eyes()) eye.style.transform = `translate(${x.toFixed(1)}px, ${y.toFixed(1)}px)`
      if (mood === 'schlaf' && zzz()) zzz()!.textContent = ZZZ[Math.floor(now / 280) % ZZZ.length]
      else if (mood === 'nicker' && zzz()) zzz()!.textContent = Math.floor(now / 400) % 2 ? 'z' : ''
      else if (zzz() && mood !== 'schlaf' && mood !== 'nicker') zzz()!.textContent = ''
      if (!reduced && !perched && mood === 'wach' && now >= nextGlitch) {
        glitchUntil = now + 80
        nextGlitch = now + 1800 + Math.random() * 1600
      }
      const glitch = !reduced && mood === 'wach' && now < glitchUntil
      const jx = glitch ? (Math.floor(now / 40) % 2 === 0 ? 1 : -1) : 0
      const nap = mood === 'nicker' ? 4 : mood === 'schlaf' ? 8 : 0
      el.style.opacity = mood === 'weg' && !perched ? '0.45' : '1'
      el.style.transform = `translate(${baseX + jx}px, ${baseY + nap}px)`
      const part = body()
      if (part) part.style.clipPath = ''
      el.style.textShadow = glitch
        ? '-2px 0 0 rgb(255 40 80 / 85%), 2px 0 0 rgb(40 180 255 / 85%)'
        : '-1px 0 0 rgb(255 40 80 / 75%), 1px 0 0 rgb(40 180 255 / 75%)'
      raf = requestAnimationFrame(tick)
    }
    const move = (e: PointerEvent) => {
      const box = el.getBoundingClientRect()
      const dx = e.clientX - (box.left + box.width / 2)
      const dy = e.clientY - (box.top + box.height / 2)
      const dist = Math.hypot(dx, dy) || 1
      const reach = Math.min(perched ? 2 : 3, dist / 50)
      tx = Math.round((dx / dist) * reach)
      ty = Math.round((dy / dist) * reach)
    }
    measure()
    fontSize = targetSize
    baseX = targetX
    baseY = targetY
    el.style.fontSize = `${Math.round(fontSize)}px`
    addEventListener('pointermove', move)
    addEventListener('resize', measure)
    raf = requestAnimationFrame(tick)
    return () => {
      cancelAnimationFrame(raf)
      removeEventListener('pointermove', move)
      removeEventListener('resize', measure)
    }
  }, [])
  return (
    <>
      <pre ref={face} aria-hidden
        className="pointer-events-none fixed top-0 left-0 z-20 m-0 whitespace-pre font-mono text-[28px] leading-none tracking-tight text-brand"
        style={{ textShadow: '-1px 0 0 rgb(255 40 80 / 75%), 1px 0 0 rgb(40 180 255 / 75%)' }}>
        <span data-face className="inline-block">{'( '}<span data-eye className="inline-block">•</span><span data-mouth>_</span><span data-eye className="inline-block">•</span>{' )'}</span>
        <span data-zzz className="inline-block w-[3ch] text-[0.45em] align-top" />
      </pre>
    </>
  )
}
