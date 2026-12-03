// @vitest-environment jsdom
//
// Faster writing: the `/` menu, files pasted or dropped into a note, and
// today's note. What matters most here is what lands on disk — an attachment
// never replaces anything, the note's link to it survives a round trip
// through the editor, and opening today's note never writes over it.

import { afterEach, describe, expect, it } from 'vitest'
import { Editor } from '@tiptap/core'
import { editorExtensions } from '../../src/editor/extensions'
import { serialize } from '../../src/editor/markdown'
import { libraryPathFor } from '../../src/editor/image'
import * as library from '../../src/fs/library'
import {
  attachmentFolder,
  attachmentName,
  attachmentSrc,
  filesFrom,
  isImageFile,
} from '../../src/lib/attachments'
import { matchSlashCommands, slashCommands, slashQueryAt } from '../../src/editor/slashCommands'
import { createMemFs, get, put } from '../helpers/memfs'

const editors: Editor[] = []
afterEach(() => {
  while (editors.length) editors.pop()!.destroy()
})

function makeEditor(markdown = ''): Editor {
  const editor = new Editor({
    element: document.createElement('div'),
    extensions: editorExtensions({
      resolveImage: async () => null,
      resolveWikilink: () => null,
      onOpenWikilink: () => {},
    }),
    content: '',
  })
  editors.push(editor)
  editor.commands.setContent(markdown, { emitUpdate: false })
  return editor
}
const md = (editor: Editor) => serialize(editor as unknown as Parameters<typeof serialize>[0])

describe('attachment names', () => {
  const now = new Date(2026, 11, 3, 17, 5, 9)

  it('gives a clipboard screenshot a dated name instead of image.png', () => {
    expect(attachmentName({ name: 'image.png', type: 'image/png' }, now)).toBe(
      'Pasted image 2026-12-03 170509.png',
    )
    expect(attachmentName({ name: '', type: 'image/jpeg' }, now)).toBe(
      'Pasted image 2026-12-03 170509.jpg',
    )
  })

  it("keeps a dropped file's own name, made safe and never hidden", () => {
    expect(attachmentName({ name: 'Q3 report.pdf', type: 'application/pdf' }, now)).toBe('Q3 report.pdf')
    expect(attachmentName({ name: 'a/b:c?.txt', type: 'text/plain' }, now)).toBe('a-b-c-.txt')
    expect(attachmentName({ name: '.env', type: '' }, now)).toBe('env')
    // A # would end an image link at a URL fragment; brackets end a wikilink.
    expect(attachmentName({ name: 'Plan #2 [draft].png', type: 'image/png' }, now)).toBe('Plan -2 -draft-.png')
  })

  it('files attachments in an Attachments folder beside the note', () => {
    expect(attachmentFolder('Ideas.md')).toBe('Attachments')
    expect(attachmentFolder('Projects/Atlas/Notes.md')).toBe('Projects/Atlas/Attachments')
  })

  it('knows an image from anything else', () => {
    expect(isImageFile('shot.PNG')).toBe(true)
    expect(isImageFile('report.pdf')).toBe(false)
  })
})

describe('the link a note keeps to an attachment', () => {
  it('is relative to the note, and resolves back to the saved file', () => {
    const cases: [string, string][] = [
      ['Ideas.md', 'Attachments/Pasted image 2026-12-03 170509.png'],
      ['Projects/Atlas/Notes.md', 'Projects/Atlas/Attachments/chart (final).png'],
      ['Journal/2026-12-03.md', 'Journal/Attachments/50% done.png'],
    ]
    for (const [note, id] of cases) {
      const src = attachmentSrc(note, id)
      expect(src.startsWith('/')).toBe(false)
      expect(src).not.toMatch(/[ ()]/)
      expect(libraryPathFor(src, note)).toBe(id)
    }
  })

  it('survives being saved by the editor and loaded again', () => {
    const src = attachmentSrc('Notes.md', 'Attachments/chart (final) v2.png')
    const editor = makeEditor('Before')
    editor
      .chain()
      .focus('end')
      .insertContent([{ type: 'image', attrs: { src, alt: 'chart (final) v2' } }])
      .run()
    const saved = md(editor)
    const reloaded = makeEditor(saved)
    expect(md(reloaded)).toBe(saved)
    let found: string | null = null
    reloaded.state.doc.descendants((node) => {
      if (node.type.name === 'image') found = node.attrs.src
    })
    expect(found).not.toBeNull()
    expect(libraryPathFor(found!, 'Notes.md')).toBe('Attachments/chart (final) v2.png')
  })
})

describe('what counts as pasting files', () => {
  const transfer = (types: string[], files: File[]) =>
    ({ types, files: Object.assign(files, { item: (i: number) => files[i] }) }) as unknown as DataTransfer

  it('takes a screenshot or a file from the clipboard', () => {
    const shot = new File(['x'], 'image.png', { type: 'image/png' })
    expect(filesFrom(transfer(['Files'], [shot]))).toEqual([shot])
  })

  it('leaves text alone, even when it came with a picture of itself', () => {
    const picture = new File(['x'], 'image.png', { type: 'image/png' })
    expect(filesFrom(transfer(['text/plain', 'text/html', 'Files'], [picture]))).toEqual([])
    expect(filesFrom(transfer(['text/plain'], []))).toEqual([])
    expect(filesFrom(null)).toEqual([])
  })
})

describe('saving an attachment', () => {
  it('never replaces a file already there', async () => {
    const dir = createMemFs()
    await put(dir, 'Attachments/shot.png', 'old')
    const id = await library.saveAttachment(dir, 'Attachments', 'shot.png', new Blob(['new']))
    expect(id).toBe('Attachments/shot 1.png')
    expect(await get(dir, 'Attachments/shot.png')).toBe('old')
    expect(await get(dir, 'Attachments/shot 1.png')).toBe('new')
  })

  it('makes the folder when the note has none yet', async () => {
    const dir = createMemFs()
    const id = await library.saveAttachment(dir, 'Projects/Atlas/Attachments', 'a.pdf', new Blob(['%PDF']))
    expect(id).toBe('Projects/Atlas/Attachments/a.pdf')
    expect(await get(dir, id)).toBe('%PDF')
  })
})

describe("today's note", () => {
  it('is made when missing', async () => {
    const dir = createMemFs()
    expect(await library.createNoteIfMissing(dir, 'Journal/2026-12-03.md', '# Thursday\n\n')).toBe(true)
    expect(await get(dir, 'Journal/2026-12-03.md')).toBe('# Thursday\n\n')
  })

  it('is never written over when it is already there', async () => {
    const dir = createMemFs()
    await put(dir, 'Journal/2026-12-03.md', 'what I wrote this morning')
    expect(await library.createNoteIfMissing(dir, 'Journal/2026-12-03.md', '# Thursday\n\n')).toBe(false)
    expect(await get(dir, 'Journal/2026-12-03.md')).toBe('what I wrote this morning')
  })

  it("refuses to guess when the library can't say whether it exists", async () => {
    const dir = createMemFs()
    await put(dir, 'Journal/2026-12-03.md', 'what I wrote this morning')
    const journal = await dir.getDirectoryHandle('Journal')
    const original = journal.getFileHandle.bind(journal)
    // A dropped connection, say: an error that isn't "not found".
    journal.getFileHandle = async (name: string, opts?: FileSystemGetFileOptions) => {
      if (!opts?.create) throw new DOMException('offline', 'NetworkError')
      return original(name, opts)
    }
    const flaky = {
      ...dir,
      getDirectoryHandle: async (name: string) => (name === 'Journal' ? journal : dir.getDirectoryHandle(name)),
    } as unknown as FileSystemDirectoryHandle
    await expect(library.createNoteIfMissing(flaky, 'Journal/2026-12-03.md', 'x')).rejects.toThrow('offline')
    expect(await get(dir, 'Journal/2026-12-03.md')).toBe('what I wrote this morning')
  })
})

describe('the / menu', () => {
  it('opens on a slash at the start of a line or after a space', () => {
    expect(slashQueryAt('/')).toEqual({ query: '', length: 1 })
    expect(slashQueryAt('Some text /tab')).toEqual({ query: 'tab', length: 4 })
  })

  it('stays out of the way of slashes that are just text', () => {
    expect(slashQueryAt('and/or')).toBeNull()
    expect(slashQueryAt('see /usr/bin')).toBeNull()
    expect(slashQueryAt('a / b')).toBeNull()
    expect(slashQueryAt('https://')).toBeNull()
  })

  it('lists everything for a bare slash, and the best match first as you type', () => {
    expect(matchSlashCommands('')).toHaveLength(slashCommands.length)
    expect(matchSlashCommands('tab')[0].name).toBe('table')
    expect(matchSlashCommands('tab')[0].label).toBe('Table')
    expect(matchSlashCommands('todo')[0].name).toBe('taskList')
    expect(matchSlashCommands('h2')[0].name).toBe('h2')
    expect(matchSlashCommands('img')[0].name).toBe('attach')
    expect(matchSlashCommands('zzz')).toEqual([])
  })

  it('turns the line into the block it names', () => {
    const editor = makeEditor('')
    editor.chain().focus().insertContent('/tab').run()
    const command = matchSlashCommands('tab')[0]
    const to = editor.state.selection.from
    editor.chain().deleteRange({ from: to - 4, to }).run()
    command.run(editor as never, { pickFiles: () => {} })
    expect(md(editor)).toContain('| --- |')
    expect(md(editor)).not.toContain('/tab')
  })
})
