// Installed from the public npm registry, not vendored: DeepSeek Harness
// (github.com/deepseek-ai/deepseek-harness, MIT) and Cua Driver
// (github.com/trycua/cua, MIT; win32-x64-msvc: MIT AND MPL-2.0).
// package-lock.json pins tarballs, integrity and licenses, including @ubjs (MPL-2.0).
import assert from 'node:assert/strict'
import { Context } from '@deepseek-ai/cordis'
import Registry from '@deepseek-ai/dsh-computer-use'
import * as Native from '@deepseek-ai/dsh-experimental-computer-use-cua-driver-native'
import SystemPrompt from '@deepseek-ai/dsh-system-prompt'
import Tools from '@deepseek-ai/dsh-tools'

// No user-supplied process, app search, screenshot, keyboard or foreground path.
// The native window belongs to the parent which launched us on its own desktop.
const [title, handle] = process.argv.slice(2)
assert.match(title, /^GXDE-DW-[0-9a-f-]{36}$/)
const target = { pid: process.ppid, window_id: Number(handle) }
assert.ok(Number.isSafeInteger(target.window_id) && target.window_id > 0)
const ctx = new Context()
try {
  await ctx.plugin(SystemPrompt, {})
  await ctx.plugin(Tools, {})
  await ctx.plugin(Registry)
  const registry = ctx.computerUse, tools = ctx.tools
  const provider = await ctx.plugin(Native, {})
  const observe = tools.get('cua_driver_native__get_window_state')
  const update = tools.get('cua_driver_native__set_value')
  const execute = (tool, args) => tool.execute(args, { signal: AbortSignal.timeout(7000) })
  async function snapshot(expected) {
    const { structuredContent: state } = await execute(observe, {
      ...target, include_accessibility_tree: true, include_screenshot: false,
    })
    assert.equal(state.pid, target.pid)
    assert.equal(state.window_id, target.window_id)
    assert.equal(state.window_title, title)
    assert.ok(!state.degraded, state.degraded_reason)
    const edits = state.elements.filter(element => element.role === 'Edit')
    assert.equal(edits.length, 1)
    const [edit] = edits
    assert.equal(edit.value, expected)
    assert.ok(edit.actions.includes('set_value') && edit.element_token)
    console.log(`${observe.name}: ${edit.role} = ${edit.value}`)
    return edit.element_token
  }
  try {
    assert.equal(registry.providerName, 'cua-driver-native')
    assert.ok(observe && update, 'The native provider must support window inspection and UIA SetValue')
    const original = 'DW-original'
    const changed = 'DW-updated'
    const set = (element_token, value) => execute(update, { ...target, element_token, value })
    const before = await snapshot(original)
    await set(before, changed)
    const after = await snapshot(changed)
    assert.notEqual(after, before, 'A new snapshot must issue a fresh token')
    await set(after, original)
    await snapshot(original)
  } finally {
    await provider.dispose()
  }
  assert.equal(registry.providerName, undefined)
  assert.equal(tools.get(observe.name), undefined)
  assert.equal(tools.get(update.name), undefined)
  console.log('native provider unloaded; registry slot and tools released')
} finally {
  await ctx.fiber.dispose()
}
