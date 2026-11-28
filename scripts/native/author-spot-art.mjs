import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { dirname, resolve } from 'node:path'

const root = resolve(import.meta.dirname, '../..')
const dataPath = resolve(root, 'content-src/data/spot.json')
const outputRoot = resolve(root, 'content-src/assets/spot')
const data = JSON.parse(await readFile(dataPath, 'utf8'))
const scenes = Array.isArray(data) ? data : data.scenes

if (!Array.isArray(scenes) || scenes.length !== 24) {
  throw new Error(`找不同应有 24 个场景，实际 ${Array.isArray(scenes) ? scenes.length : 0} 个。`)
}

const themes = {
  forest: {
    sky: ['#d8f1df', '#fff7dd'],
    ground: '#a9d17e',
    far: '#80b875',
    mid: '#6ca65f',
    accent: '#497a45',
  },
  beach: {
    sky: ['#d7f3ff', '#fff7df'],
    ground: '#f0d29a',
    far: '#72c8df',
    mid: '#d7b878',
    accent: '#2f859c',
  },
  space: {
    sky: ['#101936', '#433a70'],
    ground: '#2b3159',
    far: '#6970a6',
    mid: '#252b50',
    accent: '#f0ce74',
  },
  kitchen: {
    sky: ['#fff1d8', '#ffe0bd'],
    ground: '#d9a26c',
    far: '#e8bd8c',
    mid: '#c58b5e',
    accent: '#925a35',
  },
  garden: {
    sky: ['#e8f8df', '#fff8e8'],
    ground: '#b7d986',
    far: '#7fbd73',
    mid: '#67a85d',
    accent: '#4e7c45',
  },
  classroom: {
    sky: ['#eef4fb', '#fff7ec'],
    ground: '#d8c5a7',
    far: '#c5d9e9',
    mid: '#b8a687',
    accent: '#526f88',
  },
  farm: {
    sky: ['#e7f7d1', '#fff5d7'],
    ground: '#c7d973',
    far: '#9bbd5f',
    mid: '#86a94f',
    accent: '#61793b',
  },
  castle: {
    sky: ['#e6e3ff', '#fff3df'],
    ground: '#b8afa4',
    far: '#968b9b',
    mid: '#7b6f83',
    accent: '#5f536d',
  },
}

const escapeXml = value => String(value)
  .replaceAll('&', '&amp;')
  .replaceAll('<', '&lt;')
  .replaceAll('>', '&gt;')
  .replaceAll('"', '&quot;')

const number = (value, fallback = 0) => Number.isFinite(Number(value)) ? Number(value) : fallback

function resolveObject(object, side) {
  const override = object[side === 'right' ? 'right' : 'left']
  return { ...object, ...(override && typeof override === 'object' ? override : {}) }
}

function shapeFor(kind, size, color, accent) {
  const s = size
  switch (kind) {
    case 'sun':
      return `
        <g>
          <circle r="${s * 0.52}" fill="${color}" opacity="0.20"/>
          <circle r="${s * 0.34}" fill="${color}"/>
          ${[0, 1, 2, 3, 4, 5, 6, 7].map(i => {
            const angle = i * Math.PI / 4
            const x1 = Math.cos(angle) * s * 0.45
            const y1 = Math.sin(angle) * s * 0.45
            const x2 = Math.cos(angle) * s * 0.61
            const y2 = Math.sin(angle) * s * 0.61
            return `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${color}" stroke-width="${s * 0.055}" stroke-linecap="round"/>`
          }).join('')}
        </g>`
    case 'moon':
      return `
        <g>
          <circle r="${s * 0.50}" fill="${color}" opacity="0.18"/>
          <circle r="${s * 0.34}" fill="${color}"/>
          <circle cx="${-s * 0.10}" cy="${-s * 0.08}" r="${s * 0.055}" fill="${accent}" opacity="0.20"/>
          <circle cx="${s * 0.12}" cy="${s * 0.08}" r="${s * 0.040}" fill="${accent}" opacity="0.18"/>
        </g>`
    case 'star': {
      const points = []
      for (let i = 0; i < 10; i += 1) {
        const radius = i % 2 === 0 ? s * 0.48 : s * 0.20
        const angle = -Math.PI / 2 + i * Math.PI / 5
        points.push(`${Math.cos(angle) * radius},${Math.sin(angle) * radius}`)
      }
      return `<polygon points="${points.join(' ')}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}"/>`
    }
    case 'cloud':
      return `
        <g fill="${color}" opacity="0.94">
          <circle cx="${-s * 0.30}" cy="${s * 0.04}" r="${s * 0.20}"/>
          <circle cx="${-s * 0.06}" cy="${-s * 0.08}" r="${s * 0.26}"/>
          <circle cx="${s * 0.22}" cy="${s * 0.02}" r="${s * 0.21}"/>
          <rect x="${-s * 0.38}" y="${s * 0.00}" width="${s * 0.72}" height="${s * 0.18}" rx="${s * 0.09}"/>
        </g>`
    case 'bird':
      return `
        <g fill="none" stroke="${color}" stroke-width="${s * 0.055}" stroke-linecap="round">
          <path d="M ${-s * 0.34} 0 Q ${-s * 0.16} ${-s * 0.25} 0 0 Q ${s * 0.16} ${-s * 0.25} ${s * 0.34} 0"/>
        </g>`
    case 'tree':
      return `
        <g>
          <rect x="${-s * 0.07}" y="${-s * 0.04}" width="${s * 0.14}" height="${s * 0.54}" rx="${s * 0.04}" fill="${accent}"/>
          <circle cx="${-s * 0.20}" cy="${-s * 0.20}" r="${s * 0.27}" fill="${color}"/>
          <circle cx="${s * 0.18}" cy="${-s * 0.18}" r="${s * 0.25}" fill="${color}"/>
          <circle cx="0" cy="${-s * 0.36}" r="${s * 0.30}" fill="${color}"/>
          <circle cx="${-s * 0.10}" cy="${-s * 0.42}" r="${s * 0.10}" fill="#ffffff" opacity="0.22"/>
        </g>`
    case 'bush':
      return `
        <g fill="${color}">
          <circle cx="${-s * 0.25}" cy="${s * 0.02}" r="${s * 0.26}"/>
          <circle cx="0" cy="${-s * 0.08}" r="${s * 0.32}"/>
          <circle cx="${s * 0.26}" cy="${s * 0.02}" r="${s * 0.24}"/>
        </g>`
    case 'flower':
      return `
        <g>
          <line x1="0" y1="${s * 0.36}" x2="0" y2="${s * 0.06}" stroke="${accent}" stroke-width="${s * 0.05}" stroke-linecap="round"/>
          <circle cx="0" cy="0" r="${s * 0.10}" fill="#e6b64a"/>
          ${[0, 1, 2, 3, 4].map(i => {
            const angle = -Math.PI / 2 + i * Math.PI * 2 / 5
            return `<circle cx="${Math.cos(angle) * s * 0.20}" cy="${Math.sin(angle) * s * 0.20}" r="${s * 0.14}" fill="${color}"/>`
          }).join('')}
        </g>`
    case 'rock':
      return `<polygon points="${-s * 0.42},${s * 0.24} ${-s * 0.23},${-s * 0.22} ${s * 0.04},${-s * 0.38} ${s * 0.38},${-s * 0.10} ${s * 0.46},${s * 0.25}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>`
    case 'butterfly':
      return `
        <g>
          <ellipse cx="${-s * 0.20}" cy="0" rx="${s * 0.24}" ry="${s * 0.18}" fill="${color}" transform="rotate(-24 ${-s * 0.20} 0)"/>
          <ellipse cx="${s * 0.20}" cy="0" rx="${s * 0.24}" ry="${s * 0.18}" fill="${color}" transform="rotate(24 ${s * 0.20} 0)"/>
          <line x1="0" y1="${-s * 0.22}" x2="0" y2="${s * 0.24}" stroke="${accent}" stroke-width="${s * 0.055}" stroke-linecap="round"/>
        </g>`
    case 'house':
      return `
        <g>
          <rect x="${-s * 0.34}" y="${-s * 0.10}" width="${s * 0.68}" height="${s * 0.46}" rx="${s * 0.05}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <polygon points="${-s * 0.43},${-s * 0.08} 0,${-s * 0.46} ${s * 0.43},${-s * 0.08}" fill="${accent}"/>
          <rect x="${-s * 0.08}" y="${s * 0.12}" width="${s * 0.16}" height="${s * 0.24}" rx="${s * 0.03}" fill="${accent}"/>
          <rect x="${s * 0.14}" y="${-s * 0.01}" width="${s * 0.14}" height="${s * 0.14}" rx="${s * 0.02}" fill="#dff4fa" stroke="${accent}" stroke-width="${s * 0.02}"/>
        </g>`
    case 'cat':
      return `
        <g fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}">
          <ellipse cy="${s * 0.18}" rx="${s * 0.25}" ry="${s * 0.20}"/>
          <circle cy="${-s * 0.10}" r="${s * 0.22}"/>
          <polygon points="${-s * 0.18},${-s * 0.22} ${-s * 0.06},${-s * 0.44} ${s * 0.02},${-s * 0.22}"/>
          <polygon points="${s * 0.18},${-s * 0.22} ${s * 0.06},${-s * 0.44} ${-s * 0.02},${-s * 0.22}"/>
        </g>
        <circle cx="${-s * 0.07}" cy="${-s * 0.12}" r="${s * 0.025}" fill="${accent}"/>
        <circle cx="${s * 0.07}" cy="${-s * 0.12}" r="${s * 0.025}" fill="${accent}"/>`
    case 'bucket':
      return `
        <g>
          <polygon points="${-s * 0.30},${-s * 0.22} ${s * 0.30},${-s * 0.22} ${s * 0.22},${s * 0.38} ${-s * 0.22},${s * 0.38}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <path d="M ${-s * 0.28} ${-s * 0.20} Q 0 ${-s * 0.58} ${s * 0.28} ${-s * 0.20}" fill="none" stroke="${accent}" stroke-width="${s * 0.04}"/>
        </g>`
    case 'cup':
      return `
        <g>
          <path d="M ${-s * 0.30} ${-s * 0.14} H ${s * 0.25} L ${s * 0.20} ${s * 0.34} H ${-s * 0.24} Z" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <path d="M ${s * 0.21} ${-s * 0.03} Q ${s * 0.46} ${-s * 0.02} ${s * 0.39} ${s * 0.18}" fill="none" stroke="${accent}" stroke-width="${s * 0.05}"/>
          <path d="M ${-s * 0.13} ${-s * 0.25} Q ${-s * 0.24} ${-s * 0.46} ${-s * 0.02} ${-s * 0.58}" fill="none" stroke="#ffffff" stroke-width="${s * 0.04}" opacity="0.58"/>
        </g>`
    case 'book':
      return `
        <g>
          <rect x="${-s * 0.38}" y="${-s * 0.28}" width="${s * 0.36}" height="${s * 0.56}" rx="${s * 0.04}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}"/>
          <rect x="${s * 0.02}" y="${-s * 0.28}" width="${s * 0.36}" height="${s * 0.56}" rx="${s * 0.04}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}"/>
          <line x1="0" y1="${-s * 0.24}" x2="0" y2="${s * 0.25}" stroke="${accent}" stroke-width="${s * 0.025}"/>
        </g>`
    case 'apple':
      return `
        <g>
          <circle r="${s * 0.30}" fill="${color}"/>
          <circle cx="${-s * 0.10}" cy="${-s * 0.09}" r="${s * 0.07}" fill="#ffffff" opacity="0.22"/>
          <line x1="0" y1="${-s * 0.27}" x2="${s * 0.04}" y2="${-s * 0.44}" stroke="${accent}" stroke-width="${s * 0.04}" stroke-linecap="round"/>
          <ellipse cx="${s * 0.13}" cy="${-s * 0.37}" rx="${s * 0.13}" ry="${s * 0.065}" fill="${accent}" transform="rotate(-22 ${s * 0.13} ${-s * 0.37})"/>
        </g>`
    case 'robot':
      return `
        <g fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}">
          <rect x="${-s * 0.24}" y="${-s * 0.30}" width="${s * 0.48}" height="${s * 0.32}" rx="${s * 0.08}"/>
          <rect x="${-s * 0.30}" y="${s * 0.05}" width="${s * 0.60}" height="${s * 0.38}" rx="${s * 0.10}"/>
          <line x1="0" y1="${-s * 0.30}" x2="0" y2="${-s * 0.50}" stroke="${accent}" stroke-width="${s * 0.04}"/>
          <circle cy="${-s * 0.52}" r="${s * 0.07}"/>
        </g>
        <circle cx="${-s * 0.10}" cy="${-s * 0.16}" r="${s * 0.045}" fill="${accent}"/>
        <circle cx="${s * 0.10}" cy="${-s * 0.16}" r="${s * 0.045}" fill="${accent}"/>`
    case 'flag':
      return `
        <g>
          <line x1="${-s * 0.26}" y1="${-s * 0.48}" x2="${-s * 0.26}" y2="${s * 0.38}" stroke="${accent}" stroke-width="${s * 0.045}"/>
          <polygon points="${-s * 0.24},${-s * 0.44} ${s * 0.40},${-s * 0.28} ${-s * 0.24},${-s * 0.05}" fill="${color}"/>
        </g>`
    case 'lamp':
      return `
        <g>
          <circle cy="${-s * 0.28}" r="${s * 0.30}" fill="${color}" opacity="0.12"/>
          <polygon points="${-s * 0.25},${-s * 0.22} ${s * 0.25},${-s * 0.22} ${s * 0.16},${-s * 0.48} ${-s * 0.16},${-s * 0.48}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <line x1="0" y1="${-s * 0.20}" x2="0" y2="${s * 0.34}" stroke="${accent}" stroke-width="${s * 0.06}"/>
          <rect x="${-s * 0.22}" y="${s * 0.30}" width="${s * 0.44}" height="${s * 0.10}" rx="${s * 0.05}" fill="${accent}"/>
        </g>`
    case 'shell':
      return `
        <g fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}">
          <path d="M 0 ${s * 0.30} L ${-s * 0.38} ${-s * 0.16} Q 0 ${-s * 0.48} ${s * 0.38} ${-s * 0.16} Z"/>
          <path d="M 0 ${s * 0.26} L ${-s * 0.18} ${-s * 0.17} M 0 ${s * 0.26} L 0 ${-s * 0.34} M 0 ${s * 0.26} L ${s * 0.18} ${-s * 0.17}" fill="none"/>
        </g>`
    case 'planet':
      return `
        <g>
          <ellipse rx="${s * 0.60}" ry="${s * 0.18}" fill="none" stroke="${accent}" stroke-width="${s * 0.05}" transform="rotate(-18)"/>
          <circle r="${s * 0.32}" fill="${color}"/>
          <circle cx="${-s * 0.10}" cy="${-s * 0.06}" r="${s * 0.07}" fill="#ffffff" opacity="0.18"/>
        </g>`
    case 'rocket':
      return `
        <g>
          <path d="M 0 ${-s * 0.48} Q ${s * 0.22} ${-s * 0.16} ${s * 0.18} ${s * 0.28} H ${-s * 0.18} Q ${-s * 0.22} ${-s * 0.16} 0 ${-s * 0.48} Z" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <polygon points="${-s * 0.18},${s * 0.14} ${-s * 0.40},${s * 0.38} ${-s * 0.17},${s * 0.32}" fill="${accent}"/>
          <polygon points="${s * 0.18},${s * 0.14} ${s * 0.40},${s * 0.38} ${s * 0.17},${s * 0.32}" fill="${accent}"/>
          <circle cy="${-s * 0.12}" r="${s * 0.08}" fill="#e4f7ff" stroke="${accent}" stroke-width="${s * 0.02}"/>
          <path d="M ${-s * 0.10} ${s * 0.31} Q 0 ${s * 0.60} ${s * 0.10} ${s * 0.31}" fill="#f0a549" opacity="0.80"/>
        </g>`
    case 'mushroom':
      return `
        <g>
          <rect x="${-s * 0.12}" y="${s * 0.02}" width="${s * 0.24}" height="${s * 0.34}" rx="${s * 0.08}" fill="#f3dfc5" stroke="${accent}" stroke-width="${s * 0.025}"/>
          <path d="M ${-s * 0.38} ${s * 0.04} Q 0 ${-s * 0.48} ${s * 0.38} ${s * 0.04} Z" fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}"/>
          <circle cx="${-s * 0.15}" cy="${-s * 0.13}" r="${s * 0.06}" fill="#ffffff" opacity="0.55"/>
          <circle cx="${s * 0.14}" cy="${-s * 0.08}" r="${s * 0.05}" fill="#ffffff" opacity="0.55"/>
        </g>`
    case 'fish':
      return `
        <g>
          <ellipse rx="${s * 0.32}" ry="${s * 0.18}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}"/>
          <polygon points="${s * 0.28},0 ${s * 0.50},${-s * 0.18} ${s * 0.50},${s * 0.18}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}"/>
          <circle cx="${-s * 0.16}" cy="${-s * 0.03}" r="${s * 0.03}" fill="${accent}"/>
        </g>`
    case 'rain':
      return `
        <g stroke="${color}" stroke-width="${s * 0.055}" stroke-linecap="round">
          ${[-0.26, 0, 0.26].map(x => `<line x1="${x * s}" y1="${-s * 0.26}" x2="${x * s - s * 0.07}" y2="${s * 0.30}"/>`).join('')}
        </g>`
    case 'crab':
      return `
        <g fill="${color}" stroke="${accent}" stroke-width="${s * 0.025}">
          <ellipse cy="${s * 0.08}" rx="${s * 0.28}" ry="${s * 0.18}"/>
          <circle cx="${-s * 0.28}" cy="${s * 0.04}" r="${s * 0.14}"/>
          <circle cx="${s * 0.28}" cy="${s * 0.04}" r="${s * 0.14}"/>
          <line x1="${-s * 0.20}" y1="${s * 0.22}" x2="${-s * 0.36}" y2="${s * 0.40}" stroke-width="${s * 0.05}"/>
          <line x1="${s * 0.20}" y1="${s * 0.22}" x2="${s * 0.36}" y2="${s * 0.40}" stroke-width="${s * 0.05}"/>
        </g>
        <circle cx="${-s * 0.09}" cy="${s * 0.02}" r="${s * 0.022}" fill="${accent}"/>
        <circle cx="${s * 0.09}" cy="${s * 0.02}" r="${s * 0.022}" fill="${accent}"/>`
    case 'boat':
      return `
        <g>
          <path d="M ${-s * 0.42} ${s * 0.10} H ${s * 0.42} L ${s * 0.27} ${s * 0.34} H ${-s * 0.28} Z" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <line x1="0" y1="${-s * 0.44}" x2="0" y2="${s * 0.08}" stroke="${accent}" stroke-width="${s * 0.04}"/>
          <polygon points="0,${-s * 0.40} ${s * 0.32},${s * 0.02} 0,${s * 0.02}" fill="#fff6de" stroke="${accent}" stroke-width="${s * 0.02}"/>
        </g>`
    case 'ball':
      return `
        <g>
          <circle r="${s * 0.30}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <path d="M ${-s * 0.29} 0 Q 0 ${-s * 0.24} ${s * 0.29} 0 Q 0 ${s * 0.24} ${-s * 0.29} 0" fill="none" stroke="${accent}" stroke-width="${s * 0.025}"/>
        </g>`
    case 'tractor':
      return `
        <g>
          <rect x="${-s * 0.40}" y="${-s * 0.20}" width="${s * 0.72}" height="${s * 0.30}" rx="${s * 0.07}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <rect x="${-s * 0.18}" y="${-s * 0.40}" width="${s * 0.32}" height="${s * 0.24}" rx="${s * 0.05}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <circle cx="${-s * 0.24}" cy="${s * 0.16}" r="${s * 0.20}" fill="${accent}"/>
          <circle cx="${s * 0.24}" cy="${s * 0.18}" r="${s * 0.15}" fill="${accent}"/>
        </g>`
    default:
      return `
        <g>
          <rect x="${-s * 0.28}" y="${-s * 0.24}" width="${s * 0.56}" height="${s * 0.50}" rx="${s * 0.12}" fill="${color}" stroke="${accent}" stroke-width="${s * 0.03}"/>
          <circle cx="${-s * 0.08}" cy="${-s * 0.02}" r="${s * 0.035}" fill="${accent}"/>
          <circle cx="${s * 0.08}" cy="${-s * 0.02}" r="${s * 0.035}" fill="${accent}"/>
        </g>`
  }
}

function sceneBackdrop(theme, side) {
  const palette = themes[theme] || themes.forest
  const id = `${theme}-${side}`
  const space = theme === 'space'
  const kitchen = theme === 'kitchen'
  const classroom = theme === 'classroom'
  const castle = theme === 'castle'
  const beach = theme === 'beach'
  const stars = space
    ? Array.from({ length: 34 }, (_, index) => {
      const x = (index * 83 + 37) % 640
      const y = (index * 47 + 19) % 250
      return `<circle cx="${x}" cy="${y}" r="${1.1 + (index % 3) * 0.55}" fill="#fff7d6" opacity="${0.38 + (index % 4) * 0.1}"/>`
    }).join('')
    : ''
  const floor = kitchen
    ? '<rect x="0" y="292" width="640" height="128" fill="#cf9a64"/><rect x="22" y="302" width="596" height="100" rx="13" fill="#e8bd8c" opacity="0.55"/>'
    : classroom
      ? '<rect x="0" y="286" width="640" height="134" fill="#caa77d"/><path d="M0 330 H640 M0 375 H640" stroke="#aa8762" stroke-width="3" opacity="0.55"/>'
      : castle
        ? '<rect x="0" y="300" width="640" height="120" fill="#9c9289"/><path d="M0 326 H640 M0 364 H640 M0 400 H640" stroke="#716970" stroke-width="4" opacity="0.45"/>'
        : beach
          ? '<rect x="0" y="272" width="640" height="55" fill="#77c7df"/><rect x="0" y="320" width="640" height="100" fill="#efd19b"/><path d="M0 320 Q 120 303 240 320 T 480 320 T 720 320" fill="none" stroke="#fff8e5" stroke-width="6" opacity="0.8"/>'
          : '<rect x="0" y="292" width="640" height="128" fill="' + palette.ground + '"/><path d="M0 306 Q 160 279 320 306 T 640 302" fill="none" stroke="#ffffff" stroke-width="5" opacity="0.18"/>'
  const decor = space
    ? stars
    : kitchen
      ? '<g opacity="0.35"><rect x="50" y="56" width="120" height="90" rx="10" fill="#fff7e6" stroke="#d8b58b" stroke-width="4"/><rect x="470" y="52" width="112" height="94" rx="10" fill="#fff7e6" stroke="#d8b58b" stroke-width="4"/><line x1="110" y1="60" x2="110" y2="142" stroke="#c59668" stroke-width="3"/><line x1="526" y1="56" x2="526" y2="142" stroke="#c59668" stroke-width="3"/></g>'
      : classroom
        ? '<rect x="42" y="220" width="556" height="16" rx="6" fill="#6b5b4c"/><rect x="60" y="236" width="520" height="70" rx="5" fill="#efe0c5" stroke="#bc9d75" stroke-width="2"/><rect x="80" y="250" width="150" height="10" rx="5" fill="#bdd8e5"/><rect x="250" y="250" width="250" height="10" rx="5" fill="#e7c69b"/>'
        : castle
          ? '<path d="M25 317 V205 H70 V180 H112 V205 H160 V317 Z M478 317 V206 H527 V176 H570 V206 H620 V317 Z" fill="#8c8290" stroke="#6d6376" stroke-width="4"/><rect x="286" y="54" width="68" height="92" rx="34" fill="#b9afc4" opacity="0.35"/>'
          : theme === 'forest' || theme === 'garden' || theme === 'farm'
            ? '<path d="M0 292 Q95 212 205 290 Q330 194 470 291 Q555 227 640 282 V320 H0 Z" fill="' + palette.far + '" opacity="0.62"/><path d="M0 306 Q120 260 240 305 Q380 252 520 302 Q585 280 640 300 V330 H0 Z" fill="' + palette.mid + '" opacity="0.72"/>'
            : ''
  return `
    <defs>
      <linearGradient id="sky-${id}" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stop-color="${palette.sky[0]}"/>
        <stop offset="1" stop-color="${palette.sky[1]}"/>
      </linearGradient>
      <filter id="soft-${id}" x="-30%" y="-30%" width="160%" height="160%">
        <feDropShadow dx="0" dy="5" stdDeviation="5" flood-color="#2f271f" flood-opacity="0.18"/>
      </filter>
    </defs>
    <rect width="640" height="420" fill="url(#sky-${id})"/>
    ${decor}
    ${floor}
    <rect x="12" y="12" width="616" height="396" rx="22" fill="none" stroke="#ffffff" stroke-width="4" opacity="0.35"/>
  `
}

function renderScene(scene, side) {
  const renderObjects = (scene.objects || []).map(object => {
    const resolved = resolveObject(object, side)
    if (resolved.visible === false) return ''
    const x = number(resolved.x) * 640
    const y = number(resolved.y) * 360 + 22
    const size = number(resolved.size, 0.1) * 380
    const angle = number(resolved.angle, 0)
    const flip = resolved.flip ? -1 : 1
    const color = resolved.color || object.color || '#e7b04b'
    const accent = resolved.accent || themes[scene.theme]?.accent || '#5a4b39'
    return `
      <g filter="url(#soft-${scene.theme}-${side})" transform="translate(${x.toFixed(2)} ${y.toFixed(2)}) rotate(${angle.toFixed(2)}) scale(${flip} 1)">
        ${shapeFor(resolved.kind, size, color, accent)}
      </g>`
  }).join('')
  return `<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="640" height="420" viewBox="0 0 640 420" role="img" aria-label="${escapeXml(scene.title)} ${side === 'left' ? '原图' : '变化图'}">
  ${sceneBackdrop(scene.theme, side)}
  ${renderObjects}
</svg>
`
}

await mkdir(outputRoot, { recursive: true })
for (const scene of scenes) {
  const id = String(scene.id || '').trim()
  if (!id) throw new Error('找不同场景缺少 id。')
  for (const side of ['left', 'right']) {
    const path = resolve(outputRoot, `${id}-${side}.svg`)
    await mkdir(dirname(path), { recursive: true })
    await writeFile(path, renderScene(scene, side))
  }
}

console.log(`已生成 ${scenes.length * 2} 张找不同原创 SVG 场景图。`)
