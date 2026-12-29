// Run after mix test with node --test test/js/copy_button.test.mjs.
import assert from "node:assert/strict"
import {test} from "node:test"
import {hooks} from "../../_build/test/phoenix-colocated/good_flows/index.js"

const hook = hooks["GoodFlowsWeb.CoreComponents.CopyButton"]

async function click(value, clipboard) {
  const el = new EventTarget()
  const status = {}
  el.after = () => {}
  el.focus = () => {}
  el.dataset = {copyValue: value}
  el.querySelector = selector => selector === "[data-copy-status]" && status
  const component = {el}
  Object.defineProperty(navigator, "clipboard", {value: clipboard, configurable: true})
  try {
    hook.mounted.call(component)
    el.dispatchEvent(new Event("click"))
    await new Promise(resolve => setImmediate(resolve))
    return status.textContent
  } finally {
    hook.destroyed.call(component)
    delete navigator.clipboard
  }
}

test("the copy button writes the project URL or install command verbatim", async () => {
  for (const value of ["https://example.com/p/acme/tool", "curl https://example.com/install | sh"]) {
    const writes = []
    assert.equal(await click(value, {writeText: async text => writes.push(text)}), "Copied")
    assert.deepEqual(writes, [value])
  }
})

test("a missing or denied clipboard suggests manual copying", async () => {
  for (const clipboard of [undefined, {writeText: async () => { throw new Error("Denied") }}]) {
    assert.match(await click("install", clipboard), /copy the text manually/i)
  }
})

test("a denied clipboard falls back to copying a selection", async () => {
  const field = {style: {}, select() {}, remove() {}}
  const copied = []
  globalThis.document = {createElement: () => field, execCommand: () => copied.push(field.value) > 0}
  try {
    assert.equal(await click("my-change", undefined), "Copied")
    assert.deepEqual(copied, ["my-change"])
  } finally {
    delete globalThis.document
  }
})
