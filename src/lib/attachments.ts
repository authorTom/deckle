import { familyOf } from './fileTypes'

/**
 * Files pasted or dropped into a note.
 *
 * They are stored beside the note, in an `Attachments` folder, and the note
 * points at them with an ordinary relative Markdown link — so the note and its
 * images still go together when the folder is opened in another editor,
 * synced, or copied somewhere else.
 */

export const ATTACHMENTS_FOLDER = 'Attachments'

/** Folder an attachment for `noteId` is saved in. */
export function attachmentFolder(noteId: string): string {
  const slash = noteId.lastIndexOf('/')
  return slash === -1 ? ATTACHMENTS_FOLDER : `${noteId.slice(0, slash)}/${ATTACHMENTS_FOLDER}`
}

const EXT_FOR_TYPE: Record<string, string> = {
  'image/png': '.png',
  'image/jpeg': '.jpg',
  'image/gif': '.gif',
  'image/webp': '.webp',
  'image/avif': '.avif',
  'image/svg+xml': '.svg',
  'image/bmp': '.bmp',
}

/**
 * Characters no file system takes kindly to, control characters, and the
 * ones that would break the note's link to the file: `#` starts a URL
 * fragment in an image's src, and brackets end a `[[wikilink]]` early.
 */
// eslint-disable-next-line no-control-regex
const UNSAFE = /[/\\:*?"<>|#[\]\u0000-\u001f]/g

function stamp(now: Date): string {
  const p = (n: number) => `${n}`.padStart(2, '0')
  return (
    `${now.getFullYear()}-${p(now.getMonth() + 1)}-${p(now.getDate())} ` +
    `${p(now.getHours())}${p(now.getMinutes())}${p(now.getSeconds())}`
  )
}

/**
 * The name to save a pasted or dropped file under.
 *
 * A screenshot comes off the clipboard as `image.png` whatever it shows, so
 * that gets a dated name instead; a dropped file keeps its own, made safe. A
 * name that would be hidden (a leading dot) loses the dot — hidden files are
 * left out of the tree, and the note would point at something no one can see.
 */
export function attachmentName(
  file: { name: string; type: string },
  now: Date = new Date(),
): string {
  const ext = EXT_FOR_TYPE[file.type] ?? ''
  const raw = file.name.trim()
  if (!raw || /^image\.[a-z0-9]+$/i.test(raw)) {
    const fromName = raw.includes('.') ? raw.slice(raw.lastIndexOf('.')) : ''
    return `Pasted image ${stamp(now)}${ext || fromName || '.png'}`
  }
  const safe = raw.replace(UNSAFE, '-').replace(/^\.+/, '').trim()
  return safe || `Attachment ${stamp(now)}${ext}`
}

/** Whether the file shows in place in a note, rather than as a link to it. */
export function isImageFile(name: string): boolean {
  return familyOf(name) === 'image'
}

/**
 * The `src` a note uses for an attachment saved as `id`: relative to the
 * note's folder, and percent-encoded so a space or a bracket in the name can't
 * end the Markdown link early. (The image node decodes it again when loading.)
 */
export function attachmentSrc(noteId: string, id: string): string {
  const slash = noteId.lastIndexOf('/')
  const folder = slash === -1 ? '' : noteId.slice(0, slash + 1)
  const relative = !folder ? id : id.startsWith(folder) ? id.slice(folder.length) : `/${id}`
  return encodeURI(relative).replace(/\(/g, '%28').replace(/\)/g, '%29')
}

/** Files on a paste or drop, if it is files that are being carried. */
export function filesFrom(data: DataTransfer | null): File[] {
  if (!data?.files?.length) return []
  // Copying cells from a spreadsheet or text from a word processor carries a
  // picture of it as well as the text. The text is what was meant.
  if (data.types?.includes('text/plain')) return []
  return Array.from(data.files)
}
