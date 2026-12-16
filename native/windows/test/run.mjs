import { execFileSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

if (process.platform !== 'win32' || process.arch !== 'x64') throw Error('Requires Windows x64')

const dir = mkdtempSync(join(tmpdir(), 'GXDE-DW-'))
const fixture = join(dir, 'fixture.exe')
// Only the compiler and the private desktop's processes see these paths. Cua
// reads HOME/.cua-driver/config.json, falling back to USERPROFILE on Windows.
const options = {
  cwd: dir, windowsHide: true, stdio: ['ignore', 'inherit', 'inherit'],
  env: { ...process.env, HOME: dir, USERPROFILE: dir, APPDATA: dir, LOCALAPPDATA: dir, TEMP: dir, TMP: dir },
}
try {
  execFileSync('g++.exe', ['-std=c++17', '-municode', '-static', '-Wall', '-Wextra', '-Werror',
    join(import.meta.dirname, 'fixture.cpp'), '-o', fixture, '-luser32'], options)
  execFileSync(fixture, [process.execPath, join(import.meta.dirname, 'round-trip.mjs'),
    'GXDE-DW-' + randomUUID()], options)
} finally {
  rmSync(dir, { recursive: true, force: true })
  console.log('fixture files removed')
}
