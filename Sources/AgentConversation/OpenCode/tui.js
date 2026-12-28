// Writes what the terminal of OpenCode shows in a journal for Pavonis, and does what Pavonis asks in a file beside it.
// OpenCode loads it through OPENCODE_CLI_CONFIG_CONTENT, for the terminals that Pavonis starts only.
import { appendFileSync, closeSync, openSync, readFileSync, unlinkSync, watch } from "node:fs"
import { createEffect } from "solid-js"

const journal = process.env.PAVONIS_JOURNAL
// The most that is written of what a tool was given or said.
const longest = 20000

export default {
  id: "pavonis",
  setup(context) {
    if (!journal) return
    const commands = journal.replace(/\.jsonl$/, ".in")
    // An OpenCode that is started inside this one leaves the journal to it.
    try { closeSync(openSync(commands, "wx", 0o600)) } catch { return }

    const write = (line) => appendFileSync(journal, JSON.stringify(line) + "\n", { mode: 0o600 })
    const reason = (error) => String(error?.message ?? error)
    const failed = (error) => {
      try { write({ failed: reason(error), version: context.app?.version }) } catch {}
    }

    let shown, isReading = false, timer
    // What was written of the messages that can still change, by their id, and the messages that no longer do.
    let said = new Map(), settled = new Set(), state = ""

    const cut = (_, value) =>
      typeof value === "string" && value.length > longest ? value.slice(0, longest) : value
    const once = (key, line) => {
      const text = JSON.stringify(line)
      if (said.get(key) === text) return
      said.set(key, text)
      write(line)
    }
    const putPart = (of, index, part) => {
      const key = `${of} ${index}`
      const line = { session: shown, of, index }
      if (part.type === "text") {
        // Only what is new of a text, as it comes in small pieces.
        const before = said.get(key)
        if (before === part.text) return
        said.set(key, part.text)
        if (before !== undefined && part.text.startsWith(before)) write({ ...line, more: part.text.slice(before.length) })
        else write({ ...line, part: { type: "text", text: part.text } })
      } else if (part.type === "tool") {
        // What it says while it runs comes again at its end.
        const { metadata, content, ...rest } = part.state ?? {}
        const isOver = rest.status === "completed" || rest.status === "error"
        const kept = { ...part, state: isOver ? { ...rest, metadata, content } : rest }
        once(key, { ...line, part: JSON.parse(JSON.stringify(kept, cut)) })
      }
    }
    const put = (message) => {
      if (settled.has(message.id)) return
      const { content, files, snapshot, native, tokens, ...head } = message
      const parts = Array.isArray(content) ? content : []
      once(message.id, { session: shown, message: { ...head, images: (files ?? []).filter((file) => file.mime?.startsWith("image/")).length } })
      parts.forEach((part, index) => putPart(message.id, index, part))
      const canChange = message.type === "assistant" ? !message.time?.completed : message.status === "running"
      if (canChange) return
      settled.add(message.id)
      said.delete(message.id)
      parts.forEach((_, index) => said.delete(`${message.id} ${index}`))
    }
    const flush = () => {
      timer = undefined
      if (!shown || isReading) return
      try {
        const { message, permission, form, status } = context.data.session
        for (const one of message.list(shown) ?? []) put(one)
        const now = JSON.stringify({
          session: shown, status: status(shown), permissions: permission.list(shown) ?? [], forms: form.list(shown) ?? [],
        })
        if (now !== state) write(JSON.parse(now))
        state = now
      } catch (error) { failed(error) }
    }
    const read = async (session, tries = 5) => {
      isReading = true
      ;[said, settled, state] = [new Map(), new Set(), ""]
      try {
        write({ session, again: true, folder: context.data.session.get(session)?.location?.directory })
        let cursor
        do {
          const page = await context.client.message.list({
            sessionID: session, limit: 100, ...(cursor ? { cursor } : { order: "asc" }),
          })
          if (shown !== session) return
          page.data.forEach(put)
          cursor = page.data.length ? page.cursor.next : undefined
        } while (cursor)
      } catch (error) {
        if (shown !== session) return
        // Its server may be starting again. Another kind of error is an OpenCode that changed.
        if (tries > 0 && !(error instanceof TypeError)) {
          setTimeout(() => { if (shown === session) read(session, tries - 1) }, 1000)
          return
        }
        failed(error)
      }
      isReading = false
      flush()
    }

    createEffect(() => {
      const route = context.ui.router.current()
      // A page of a plugin is over the session, which is still the one of this terminal.
      if (route.type !== "session" && route.type !== "home") return
      const session = route.type === "session" ? route.sessionID : null
      if (session === shown) return
      shown = session
      write({ shown, version: context.app.version })
      if (session) read(session)
    })
    const stop = context.data.listen(({ details }) => {
      if (!shown || details?.data?.sessionID !== shown) return
      // Messages were taken away, or put back.
      if (details.type.startsWith("session.revert.")) read(shown)
      else timer ??= setTimeout(flush, 100)
    })

    // Whether nothing is typed, so that a message can be typed as the user would: OpenCode gives its agent and its
    // model only to what comes from its field.
    const checkField = () => {
      const field = context.renderer.currentFocusedRenderable
      if (typeof field?.plainText !== "string" || field.plainText !== "") {
        throw new Error("field")
      }
    }
    const run = ({ session = shown, permission, form, answer, field, resume }) => {
      if (field) return checkField()
      const { client } = context
      if (permission) return client.permission.reply({ sessionID: session, requestID: permission, decision: answer })
      if (form) return client.session.form.reply({ sessionID: session, formID: form, answer })
      if (session) return client.session.interrupt({ sessionID: session, resume })
    }
    let done = 0
    const obey = async () => {
      let lines
      try { lines = readFileSync(commands, "utf8").split("\n").slice(0, -1) } catch { return }
      const asked = lines.slice(done)
      done = lines.length
      for (const line of asked) {
        const { id, ...command } = JSON.parse(line)
        try {
          await run(command)
          write({ did: id })
        } catch (error) { write({ did: id, error: reason(error) }) }
      }
    }
    const watcher = watch(commands, obey)
    return () => {
      stop()
      watcher.close()
      clearTimeout(timer)
      try { unlinkSync(commands) } catch {}
    }
  },
}
