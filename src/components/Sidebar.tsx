import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from 'react'
import type { CSSProperties, DragEvent, KeyboardEvent } from 'react'
import {
  Activity,
  Bookmark,
  Bot,
  ChevronRight,
  FilePlus,
  FileText,
  FolderInput,
  FolderOpen,
  FolderPlus,
  FolderUp,
  ListTodo,
  Package,
  PanelLeftClose,
  Pencil,
  Plus,
  Search,
  Settings,
  Trash,
  Trash2,
  Upload,
  X,
} from 'lucide-react'
import DeckleMark from './DeckleMark'
import OverflowMenu, { type MenuItem } from './OverflowMenu'
import type { PanelTab } from './TaskPanel'
import type { StorageKind } from './AboutModal'
import type { TreeNode } from '../fs/library'
import type { SaveState, SearchResult } from '../hooks/useNotes'
import { iconFor } from '../lib/fileTypes'
import { dragHasFiles } from '../lib/importMarkdown'
import { rectOf, type FlightOrigin } from '../lib/motion'
import { MOD_KEY } from '../lib/platform'
import type { TodaySummary } from '../tasks/today'

/** What the section switcher can show: the notes themselves, or a docked panel. */
export type SidebarSection = 'notes' | PanelTab

/**
 * The switcher's five places. Projects is not among them: it stays reachable
 * from the docked panel's own tabs, the command palette and the phone's bar.
 */
const SECTIONS: { id: SidebarSection; label: string; Icon: typeof Activity; title?: string }[] = [
  { id: 'notes', label: 'Notes', Icon: FileText },
  { id: 'tasks', label: 'Tasks', Icon: ListTodo, title: 'Tasks (Ctrl/Cmd+Shift+A)' },
  { id: 'activity', label: 'Activity', Icon: Activity },
  { id: 'bookmarks', label: 'Saved', Icon: Bookmark, title: 'Saved links (bookmarks)' },
  { id: 'agents', label: 'Agents', Icon: Bot },
]

/** Where the library lives, in the words the gate used to offer it. */
const STORAGE_LABEL: Record<StorageKind, string> = {
  server: 'On this server',
  disk: 'Folder on this device',
  browser: 'In this browser',
}

/** What "saved" means for each backend, for the footer's status line. */
const SAVED_LABEL: Record<StorageKind, string> = {
  server: 'Saved to server',
  disk: 'Saved locally',
  browser: 'Saved in browser',
}

/**
 * A folder's badge colour: one of six, chosen by a stable hash of its path so a
 * folder keeps its colour across sessions and devices. Renaming a folder can
 * change it, which is the honest consequence of keying on the only identity a
 * folder has.
 */
export function badgeIndex(path: string): number {
  let h = 5381
  for (let i = 0; i < path.length; i++) h = ((h << 5) + h + path.charCodeAt(i)) | 0
  return (Math.abs(h) % 6) + 1
}

/** Initials for the footer's avatar: the first letters of the first two words. */
function initialsOf(name: string): string {
  const words = name.trim().split(/\s+/).filter(Boolean)
  const letters = words.slice(0, 2).map((w) => [...w][0] ?? '')
  return letters.join('').toUpperCase() || 'D'
}

interface SidebarProps {
  tree: TreeNode[]
  activeId: string | null
  open: boolean
  libraryName: string | null
  query: string
  searchResults: SearchResult[] | null
  onQueryChange: (q: string) => void
  /** `origin` is the row's rect, which the incoming note's title flies from. */
  onSelect: (id: string, origin: FlightOrigin | null) => void
  /** Just-created note, whose row shows as still-wet ink. */
  justCreatedId: string | null
  /** Just-restored note. Same wet ink: it was placed on the page. */
  justPlacedId: string | null
  onCreate: () => void
  onCreateInFolder: (folderPath: string) => void
  /** Create a folder with a name the user typed inline. */
  onCreateFolder: (parentPath: string, name: string) => void
  onDeleteFolder: (folderPath: string) => void
  onRenameFolder: (folderPath: string, newName: string) => void
  onRenameNote: (id: string, newTitle: string) => void
  onMoveNote: (id: string, targetFolderPath: string) => void
  /** Ask for a destination in a dialog, for when dragging isn't practical. */
  onRequestMove: (id: string) => void
  onDelete: (id: string) => void
  onSwitchLibrary: () => void
  onOpenTrash: () => void
  /** Which section the switcher shows as current. */
  section: SidebarSection
  /** Go to a section: 'notes' puts the docked panel away, the rest open it. */
  onSection: (section: SidebarSection) => void
  /** Today's tasks for the card, or null to hide it. */
  today: TodaySummary | null
  /** Open the Tasks panel on its Today view. */
  onOpenToday: () => void
  onOpenPalette: () => void
  /** Put the sidebar away. Only offered where it is a drawer. */
  onClose: () => void
  storageKind: StorageKind
  saveState: SaveState
  /** Open the file picker (App owns the inputs, so the palette can use them too). */
  onOpenImport: () => void
  onOpenFolderImport: () => void
  /** A drop carrying files or folders, destined for `targetFolder`. */
  onDropFiles: (transfer: DataTransfer, targetFolder: string) => void
  onOpenExport: () => void
}

const ROOT = '__root__'
/** How long consecutive keystrokes count as one type-ahead search. */
const TYPEAHEAD_MS = 700
/** How long a shut folder must be hovered, mid-drag, before it springs open.
 *  Long enough that passing over one on the way somewhere else doesn't. */
const SPRING_MS = 550

/** A row as actually drawn: the tree flattened down to what's currently visible. */
interface Row {
  id: string
  /** A folder, a note ('file'), or any other file ('asset'). */
  kind: 'folder' | 'file' | 'asset'
  /** Folder name, note title, or a file's whole name. */
  label: string
  depth: number
}

/** Folder ids that are ancestors of a note path, e.g. "a/b/n.md" → ["a","a/b"]. */
function ancestorFolderIds(id: string): string[] {
  const parts = id.split('/')
  parts.pop() // drop the file name
  const result: string[] = []
  let acc = ''
  for (const part of parts) {
    acc = acc ? `${acc}/${part}` : part
    result.push(acc)
  }
  return result
}

function parentOf(id: string): string {
  return id.includes('/') ? id.slice(0, id.lastIndexOf('/')) : ''
}

/**
 * A row's indent, plus its depth as a custom property: the stylesheet draws one
 * guide line per level from it, so nesting reads at a glance without a nested
 * DOM to hang borders on.
 */
function indentStyle(depth: number): CSSProperties {
  return { paddingLeft: 8 + depth * 14, '--depth': depth } as CSSProperties
}

/**
 * Inline text field used for both renaming a row and naming a new folder.
 *
 * Declared at module scope on purpose: nested inside Sidebar it would be a new
 * component type on every render, so React would remount it — and a half-typed
 * name would vanish the moment anything else in the sidebar changed.
 */
function NameInput({
  defaultValue,
  depth,
  onCommit,
  onCancel,
  label,
}: {
  defaultValue: string
  depth: number
  onCommit: (value: string) => void
  onCancel: () => void
  label: string
}) {
  return (
    <div className="tree-row tree-row-editing" style={indentStyle(depth)}>
      <input
        className="tree-input"
        defaultValue={defaultValue}
        aria-label={label}
        autoFocus
        onFocus={(e) => e.target.select()}
        onBlur={(e) => onCommit(e.target.value)}
        onKeyDown={(e) => {
          e.stopPropagation()
          if (e.key === 'Enter') {
            e.preventDefault()
            onCommit((e.target as HTMLInputElement).value)
          } else if (e.key === 'Escape') {
            e.preventDefault()
            onCancel()
          }
        }}
      />
    </div>
  )
}

export default function Sidebar({
  tree,
  activeId,
  open,
  libraryName,
  query,
  searchResults,
  onQueryChange,
  onSelect,
  justCreatedId,
  justPlacedId,
  onCreate,
  onCreateInFolder,
  onCreateFolder,
  onDeleteFolder,
  onRenameFolder,
  onRenameNote,
  onMoveNote,
  onRequestMove,
  onDelete,
  onSwitchLibrary,
  onOpenTrash,
  section,
  onSection,
  today,
  onOpenToday,
  onOpenPalette,
  onClose,
  storageKind,
  saveState,
  onOpenImport,
  onOpenFolderImport,
  onDropFiles,
  onOpenExport,
}: SidebarProps) {
  const [expanded, setExpanded] = useState<Set<string>>(new Set())
  const [dragOverId, setDragOverId] = useState<string | null>(null)
  const [draggingId, setDraggingId] = useState<string | null>(null)
  /** Row currently being renamed in place. */
  const [renaming, setRenaming] = useState<string | null>(null)
  /** Parent folder awaiting a name for a new subfolder ("" = library root). */
  const [creatingIn, setCreatingIn] = useState<string | null>(null)
  /** Roving tabindex: the one row that's reachable with Tab. */
  const [focusedId, setFocusedId] = useState<string | null>(null)
  const treeRef = useRef<HTMLDivElement>(null)
  const typeahead = useRef({ buffer: '', at: 0 })
  /** Shut folder currently being hovered with something in hand, and the timer
   *  that will open it. See `armSpring`. */
  const spring = useRef<{ id: string | null; timer?: ReturnType<typeof setTimeout> }>({
    id: null,
  })

  // Auto-expand the folders leading to the active note.
  useEffect(() => {
    if (!activeId) return
    setExpanded((prev) => {
      const next = new Set(prev)
      for (const id of ancestorFolderIds(activeId)) next.add(id)
      return next
    })
  }, [activeId])

  const toggle = useCallback(
    (id: string) =>
      setExpanded((prev) => {
        const next = new Set(prev)
        if (next.has(id)) next.delete(id)
        else next.add(id)
        return next
      }),
    [],
  )

  const expand = useCallback(
    (id: string) => setExpanded((prev) => new Set(prev).add(id)),
    [],
  )

  /** Visible rows, in draw order — the basis for all keyboard movement. */
  const rows = useMemo(() => {
    const out: Row[] = []
    const walk = (nodes: TreeNode[], depth: number) => {
      for (const node of nodes) {
        if (node.kind === 'folder') {
          out.push({ id: node.id, kind: 'folder', label: node.name, depth })
          if (expanded.has(node.id)) walk(node.children, depth + 1)
        } else {
          out.push({ id: node.id, kind: node.kind, label: node.title, depth })
        }
      }
    }
    walk(tree, 0)
    return out
  }, [tree, expanded])

  const focusRow = useCallback((id: string) => {
    setFocusedId(id)
    requestAnimationFrame(() => {
      treeRef.current
        ?.querySelector<HTMLElement>(`[data-row-id="${CSS.escape(id)}"]`)
        ?.focus()
    })
  }, [])

  // Keep the roving tabstop pointing at something that still exists.
  useEffect(() => {
    if (focusedId && rows.some((r) => r.id === focusedId)) return
    setFocusedId(activeId ?? rows[0]?.id ?? null)
  }, [rows, focusedId, activeId])

  const cancelSpring = useCallback(() => {
    if (spring.current.timer) clearTimeout(spring.current.timer)
    spring.current = { id: null }
  }, [])

  /**
   * Spring-loaded folders: hold a dragged note over a shut folder and it opens,
   * so a note can be carried down into a subfolder in one gesture instead of
   * dropping it, expanding the folder, and picking it up again.
   */
  const armSpring = useCallback(
    (folderId: string) => {
      if (spring.current.id === folderId) return
      cancelSpring()
      spring.current = {
        id: folderId,
        timer: setTimeout(() => expand(folderId), SPRING_MS),
      }
    },
    [cancelSpring, expand],
  )

  /**
   * Unmark the drop target — but only once the drag has really left the tree.
   *
   * Every row a drag passes over fires its own `dragleave`, and `dragover`
   * only keeps coming while the pointer is *moving*: a row that cleared the
   * mark on its own leave would strobe it off and on all the way down a
   * folder, and leave it off entirely wherever the drag paused. `relatedTarget`
   * is the element being entered, so a leave that lands on another row of the
   * tree is a step sideways, not a departure.
   */
  const onTreeDragLeave = useCallback((e: DragEvent) => {
    const to = e.relatedTarget as Node | null
    if (to && treeRef.current?.contains(to)) return
    setDragOverId(null)
  }, [])

  // A drag can end anywhere — outside the window included — so never leave a
  // timer running behind an unmounted tree.
  useEffect(() => cancelSpring, [cancelSpring])

  const startCreateFolder = useCallback(
    (parentPath: string) => {
      if (parentPath) expand(parentPath)
      setCreatingIn(parentPath)
    },
    [expand],
  )

  const commitCreateFolder = useCallback(
    (name: string) => {
      const parent = creatingIn
      setCreatingIn(null)
      const trimmed = name.trim()
      if (parent === null || !trimmed) return
      onCreateFolder(parent, trimmed)
    },
    [creatingIn, onCreateFolder],
  )

  const commitRename = useCallback(
    (row: Row, name: string) => {
      setRenaming(null)
      const trimmed = name.trim()
      if (!trimmed || trimmed === row.label) return
      if (row.kind === 'folder') onRenameFolder(row.id, trimmed)
      else onRenameNote(row.id, trimmed)
    },
    [onRenameFolder, onRenameNote],
  )

  /**
   * The folder a row stands for as a drop target.
   *
   * A note row means the folder it lives in — dropping onto a note used to fall
   * through to the tree background and file the note at the library root, which
   * is never what dropping it next to its new neighbours was meant to say.
   */
  const dropFolderOf = (row: Row) => (row.kind === 'folder' ? row.id : parentOf(row.id))

  /** A drop is either a note being dragged within the tree, or files from
   *  outside the browser — the same target folder receives both. */
  const handleDrop = (e: DragEvent, targetFolderPath: string) => {
    e.preventDefault()
    e.stopPropagation()
    setDragOverId(null)
    setDraggingId(null)
    cancelSpring()

    if (dragHasFiles(e.dataTransfer)) {
      onDropFiles(e.dataTransfer, targetFolderPath)
      if (targetFolderPath) expand(targetFolderPath)
      return
    }

    // A tab being dragged along the strip isn't a request to move the file.
    if (e.dataTransfer.types.includes('application/x-deckle-tab')) return

    const id = e.dataTransfer.getData('text/plain')
    if (!id) return
    onMoveNote(id, targetFolderPath)
    if (targetFolderPath) expand(targetFolderPath)
  }

  const onTreeKeyDown = (e: KeyboardEvent, row: Row) => {
    const index = rows.findIndex((r) => r.id === row.id)
    const move = (to: number) => {
      const next = rows[Math.max(0, Math.min(to, rows.length - 1))]
      if (next) focusRow(next.id)
    }

    // Alt/Option+M moves a note or file to another folder: the keyboard's way
    // to do what dragging does. Matched on the physical key, because
    // Option+M types "µ" on a Mac; a bare letter belongs to type-ahead, and the
    // browser keeps F6 for itself.
    if (e.altKey && !e.metaKey && !e.ctrlKey && e.code === 'KeyM') {
      e.preventDefault()
      if (row.kind !== 'folder') onRequestMove(row.id)
      return
    }
    // Alt+N: a new note in this folder (or the note's own folder); with Shift,
    // a new subfolder. The keyboard's way to the row's hover buttons.
    if (e.altKey && !e.metaKey && !e.ctrlKey && e.code === 'KeyN') {
      e.preventDefault()
      const folder = row.kind === 'folder' ? row.id : (parentOf(row.id) ?? '')
      if (e.shiftKey) startCreateFolder(folder)
      else onCreateInFolder(folder)
      return
    }

    switch (e.key) {
      case 'ArrowDown':
        e.preventDefault()
        move(index + 1)
        return
      case 'ArrowUp':
        e.preventDefault()
        move(index - 1)
        return
      case 'Home':
        e.preventDefault()
        move(0)
        return
      case 'End':
        e.preventDefault()
        move(rows.length - 1)
        return
      case 'ArrowRight':
        e.preventDefault()
        // Open a closed folder; step into an open one.
        if (row.kind === 'folder' && !expanded.has(row.id)) expand(row.id)
        else move(index + 1)
        return
      case 'ArrowLeft': {
        e.preventDefault()
        if (row.kind === 'folder' && expanded.has(row.id)) {
          toggle(row.id)
          return
        }
        const parent = parentOf(row.id)
        if (parent) focusRow(parent)
        return
      }
      case 'Enter':
      case ' ':
        e.preventDefault()
        if (row.kind === 'folder') toggle(row.id)
        else
          onSelect(
            row.id,
            rectOf((e.currentTarget as HTMLElement).querySelector('.tree-label')),
          )
        return
      case 'F2':
        e.preventDefault()
        setRenaming(row.id)
        return
      case 'Delete':
      case 'Backspace':
        e.preventDefault()
        if (row.kind === 'folder') onDeleteFolder(row.id)
        else onDelete(row.id)
        return
    }

    // Type-ahead: jump to the next row starting with what's been typed.
    if (e.key.length !== 1 || e.metaKey || e.ctrlKey || e.altKey) return
    const now = Date.now()
    const ta = typeahead.current
    ta.buffer = now - ta.at > TYPEAHEAD_MS ? e.key : ta.buffer + e.key
    ta.at = now
    const needle = ta.buffer.toLowerCase()
    const ordered = [...rows.slice(index + 1), ...rows.slice(0, index + 1)]
    const hit = ordered.find((r) => r.label.toLowerCase().startsWith(needle))
    if (hit) {
      e.preventDefault()
      focusRow(hit.id)
    }
  }

  const renderRow = (row: Row) => {
    const indent = indentStyle(row.depth)
    const isFolder = row.kind === 'folder'
    const noun = isFolder ? 'folder' : row.kind === 'asset' ? 'file' : 'note'
    const RowIcon = isFolder ? null : iconFor({ kind: row.kind as 'file' | 'asset', name: row.label })
    const isOpen = isFolder && expanded.has(row.id)
    // Where a drop on this row lands, and which row lights up to say so: a note
    // row hands the drop to its folder, so that folder's row shows the target.
    const dropFolder = dropFolderOf(row)
    const dropId = dropFolder || ROOT

    if (renaming === row.id) {
      return (
        <NameInput
          key={`edit-${row.id}`}
          defaultValue={row.label}
          depth={row.depth}
          label={isFolder ? 'Folder name' : row.kind === 'asset' ? 'File name' : 'Note title'}
          onCommit={(value) => commitRename(row, value)}
          onCancel={() => setRenaming(null)}
        />
      )
    }

    return (
      <Fragment key={row.id}>
        <div
          data-row-id={row.id}
          role="treeitem"
          tabIndex={focusedId === row.id ? 0 : -1}
          aria-expanded={isFolder ? isOpen : undefined}
          aria-selected={row.id === activeId}
          aria-level={row.depth + 1}
          aria-keyshortcuts={isFolder ? 'F2 Delete Alt+N Alt+Shift+N' : 'F2 Delete Alt+M Alt+N'}
          draggable={!isFolder}
          style={indent}
          className={[
            'tree-row',
            isFolder ? 'folder-row' : row.kind === 'asset' ? 'file-row asset-row' : 'file-row',
            row.id === activeId ? 'active' : '',
            dragOverId === row.id ? 'drop-target' : '',
            draggingId === row.id ? 'dragging' : '',
            row.id === justCreatedId || row.id === justPlacedId ? 'wet' : '',
          ]
            .filter(Boolean)
            .join(' ')}
          onClick={(e) =>
            isFolder
              ? toggle(row.id)
              : onSelect(row.id, rectOf(e.currentTarget.querySelector('.tree-label')))
          }
          onDoubleClick={() => setRenaming(row.id)}
          onFocus={() => setFocusedId(row.id)}
          onKeyDown={(e) => onTreeKeyDown(e, row)}
          onDragStart={
            isFolder
              ? undefined
              : (e) => {
                  e.dataTransfer.setData('text/plain', row.id)
                  e.dataTransfer.effectAllowed = 'move'
                  setDraggingId(row.id)
                }
          }
          onDragEnd={() => {
            setDragOverId(null)
            setDraggingId(null)
            cancelSpring()
          }}
          onDragOver={(e) => {
            e.preventDefault()
            e.stopPropagation()
            setDragOverId(dropId)
            if (isFolder && !isOpen) armSpring(row.id)
            else cancelSpring()
          }}
          // The mark itself is cleared by the tree, not by the row: see
          // onTreeDragLeave. All a row has to let go of is its spring.
          onDragLeave={() => {
            if (spring.current.id === row.id) cancelSpring()
          }}
          onDrop={(e) => handleDrop(e, dropFolder)}
        >
          <span className="tree-icon">
            {isFolder ? (
              // The folder's initial on its own colour, rather than one folder
              // icon repeated down the tree: the colour lets a folder be found
              // by eye, and the letter says which one it is.
              <span className={`folder-badge badge-${badgeIndex(row.id)}`} aria-hidden="true">
                {[...row.label][0]?.toUpperCase() ?? ''}
              </span>
            ) : (
              RowIcon && <RowIcon size={15} />
            )}
          </span>
          <span className="tree-label">{row.label}</span>
          {row.id === activeId && <span className="tree-active-dot" aria-hidden="true" />}

          {/* Pointer shortcuts. Each has a key on the row (F2, Delete, Alt+M,
              Alt+N, Alt+Shift+N), so they are kept out of the accessibility
              tree rather than nested, unreachable, inside a treeitem. */}
          <span className="tree-actions" aria-hidden="true">
            {isFolder && (
              <>
                <button
                  type="button"
                  className="tree-action"
                  tabIndex={-1}
                  title="New subfolder"
                  aria-label={`New subfolder in ${row.label}`}
                  onClick={(e) => {
                    e.stopPropagation()
                    startCreateFolder(row.id)
                  }}
                >
                  <FolderPlus size={15} />
                </button>
                <button
                  type="button"
                  className="tree-action"
                  tabIndex={-1}
                  title="New note in this folder"
                  aria-label={`New note in ${row.label}`}
                  onClick={(e) => {
                    e.stopPropagation()
                    onCreateInFolder(row.id)
                  }}
                >
                  <FilePlus size={15} />
                </button>
              </>
            )}
            {!isFolder && (
              <button
                type="button"
                className="tree-action"
                tabIndex={-1}
                title="Move to another folder"
                aria-label={`Move ${row.label} to another folder`}
                onClick={(e) => {
                  e.stopPropagation()
                  onRequestMove(row.id)
                }}
              >
                <FolderInput size={14} />
              </button>
            )}
            <button
              type="button"
              className="tree-action"
              tabIndex={-1}
              title={`Rename ${noun}`}
              aria-label={`Rename ${row.label}`}
              onClick={(e) => {
                e.stopPropagation()
                setRenaming(row.id)
              }}
            >
              <Pencil size={14} />
            </button>
            <button
              type="button"
              className="tree-action danger"
              tabIndex={-1}
              title={`Delete ${noun}`}
              aria-label={`Delete ${row.label}`}
              onClick={(e) => {
                e.stopPropagation()
                if (isFolder) onDeleteFolder(row.id)
                else onDelete(row.id)
              }}
            >
              <Trash2 size={isFolder ? 15 : 14} />
            </button>
          </span>
          {isFolder && (
            <span className="tree-chevron">
              <ChevronRight size={15} className="chevron-icon" />
            </span>
          )}
        </div>

        {/* A new subfolder is named in place, directly under its parent. */}
        {creatingIn === row.id && (
          <NameInput
            defaultValue="New Folder"
            depth={row.depth + 1}
            label="New folder name"
            onCommit={commitCreateFolder}
            onCancel={() => setCreatingIn(null)}
          />
        )}
      </Fragment>
    )
  }

  const renderResults = (results: SearchResult[]) => {
    if (results.length === 0) {
      return (
        <div className="sidebar-empty">
          Nothing matches — note titles and text, file names and folders were all checked.
        </div>
      )
    }
    return (
      <div className="note-tree">
        {/* A row holding two controls side by side: the result itself, which
            opens it, and a Move button — having found a note by searching is
            exactly when moving it is easiest to ask for. Siblings rather than
            one inside the other: a control can't contain another. */}
        {results.map((r) => {
          const ResultIcon = iconFor({ kind: r.kind, name: r.name })
          return (
          <div
            key={r.id}
            className={`tree-row file-row search-result${
              r.id === activeId ? ' active' : ''
            }`}
            onClick={(e) =>
              onSelect(r.id, rectOf(e.currentTarget.querySelector('.tree-label')))
            }
          >
            <button
              type="button"
              className="search-result-open"
              aria-current={r.id === activeId ? 'page' : undefined}
              aria-keyshortcuts="Alt+M"
              onKeyDown={(e) => {
                if (e.altKey && !e.metaKey && !e.ctrlKey && e.code === 'KeyM') {
                  e.preventDefault()
                  onRequestMove(r.id)
                }
              }}
            >
              <span className="tree-icon">
                <ResultIcon size={15} />
              </span>
              <span className="search-result-body">
                <span className="tree-label">{r.title}</span>
                {r.folderPath && (
                  <span className="search-result-path">{r.folderPath}</span>
                )}
                {r.snippet && (
                  <span className="search-result-snippet">{r.snippet}</span>
                )}
              </span>
            </button>
            {/* A sibling now, so it can be announced; Alt+M is its key. */}
            <span className="tree-actions">
              <button
                type="button"
                className="tree-action"
                tabIndex={-1}
                title="Move to another folder"
                aria-label={`Move ${r.title} to another folder`}
                onClick={(e) => {
                  e.stopPropagation()
                  onRequestMove(r.id)
                }}
              >
                <FolderInput size={14} />
              </button>
            </span>
          </div>
          )
        })}
      </div>
    )
  }

  const libraryMenu: MenuItem[] = [
    {
      id: 'new-folder',
      label: 'New folder',
      Icon: FolderPlus,
      run: () => startCreateFolder(''),
    },
    {
      id: 'trash',
      label: 'Recycle Bin',
      Icon: Trash,
      separated: true,
      run: onOpenTrash,
    },
    {
      id: 'import',
      label: 'Import files or a ZIP…',
      Icon: Upload,
      separated: true,
      run: onOpenImport,
    },
    {
      id: 'import-folder',
      label: 'Import a folder…',
      Icon: FolderUp,
      run: onOpenFolderImport,
    },
    {
      id: 'export',
      label: 'Export library as ZIP…',
      Icon: Package,
      run: onOpenExport,
    },
    {
      id: 'switch',
      label: 'Open a different folder…',
      Icon: FolderOpen,
      separated: true,
      run: onSwitchLibrary,
    },
  ]

  /** Every note and file in the library, for the count beside its label. */
  const itemCount = useMemo(() => {
    let n = 0
    const walk = (nodes: TreeNode[]) => {
      for (const node of nodes) {
        if (node.kind === 'folder') walk(node.children)
        else n += 1
      }
    }
    walk(tree)
    return n
  }, [tree])

  const switcherRef = useRef<HTMLDivElement>(null)

  /** Arrow keys move between sections; Enter or Space goes to one. Moving focus
   *  doesn't open a panel, so arrowing across doesn't flash four panels open. */
  const onSwitcherKeyDown = (e: KeyboardEvent<HTMLButtonElement>, index: number) => {
    const last = SECTIONS.length - 1
    const to =
      e.key === 'ArrowRight' ? (index === last ? 0 : index + 1)
      : e.key === 'ArrowLeft' ? (index === 0 ? last : index - 1)
      : e.key === 'Home' ? 0
      : e.key === 'End' ? last
      : null
    if (to === null) return
    e.preventDefault()
    switcherRef.current?.querySelectorAll<HTMLButtonElement>('[role="tab"]')[to]?.focus()
  }

  const name = libraryName ?? 'Notes'
  const paletteKey = MOD_KEY === '⌘' ? '⌘K' : 'Ctrl K'
  const location = storageKind === 'server' ? window.location.host : STORAGE_LABEL[storageKind]
  const todayLabel = new Date().toLocaleDateString('en-GB', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
  })
  const saveLabel =
    saveState === 'saving'
      ? 'Saving…'
      : saveState === 'unsaved'
        ? 'Unsaved changes'
        : saveState === 'error'
          ? 'Not saved'
          : SAVED_LABEL[storageKind]

  return (
    <aside className={`sidebar${open ? ' open' : ''}`}>
      <div className="sidebar-header">
        <button
          type="button"
          className="library-switch"
          onClick={onSwitchLibrary}
          title="Switch library"
        >
          <span className="library-mark" aria-hidden="true">
            <DeckleMark size={20} className="library-mark-glyph" />
          </span>
          <span className="library-text">
            <span className="sidebar-title">{name}</span>
            <span className="library-location">{location}</span>
          </span>
          <span className="visually-hidden">, switch library</span>
        </button>
        {/* The sidebar only goes away where it is a drawer; on a desktop it is
            part of the layout and focus mode is how it leaves. */}
        <button
          type="button"
          className="icon-btn sidebar-close"
          onClick={onClose}
          title="Close sidebar"
          aria-label="Close sidebar"
        >
          <PanelLeftClose size={18} />
        </button>
      </div>

      <div className="section-switcher" role="tablist" aria-label="Sections" ref={switcherRef}>
        {SECTIONS.map(({ id, label, Icon, title }, i) => (
          <button
            key={id}
            type="button"
            role="tab"
            aria-selected={section === id}
            tabIndex={section === id ? 0 : -1}
            className={`section-tab${section === id ? ' active' : ''}`}
            onClick={() => onSection(id)}
            onKeyDown={(e) => onSwitcherKeyDown(e, i)}
            title={title ?? label}
          >
            <Icon size={18} aria-hidden="true" />
            <span className="section-tab-label">{label}</span>
          </button>
        ))}
      </div>

      <div className="sidebar-search-row">
        <div className="sidebar-search">
          <Search size={16} />
          <input
            value={query}
            onChange={(e) => onQueryChange(e.target.value)}
            placeholder="Search"
            aria-label="Search notes and files"
          />
          {query ? (
            <button
              type="button"
              className="search-clear"
              onClick={() => onQueryChange('')}
              title="Clear search"
              aria-label="Clear search"
            >
              <X size={14} />
            </button>
          ) : (
            <button
              type="button"
              className="search-kbd"
              onClick={onOpenPalette}
              title={`Search and commands (${MOD_KEY}+K)`}
              // The keycap is what shows, so it ends the name: a voice user
              // saying what they see ("click Command K") still reaches it.
              aria-label={`Search and commands, ${paletteKey}`}
              aria-keyshortcuts="Control+K Meta+K"
            >
              <kbd>{paletteKey}</kbd>
            </button>
          )}
        </div>
        <button
          type="button"
          className="sidebar-new"
          onClick={onCreate}
          title="New note"
          aria-label="New note"
        >
          <Plus size={20} />
        </button>
      </div>

      {today && (
        <button type="button" className="today-card" onClick={onOpenToday}>
          <span className="today-head">
            <span className="today-title">Today · {todayLabel}</span>
            <span className="today-count">
              {today.done} of {today.total} done
            </span>
          </span>
          <span className="today-bar" aria-hidden="true">
            {today.segments.map((filled, i) => (
              <span key={i} className={`today-seg${filled ? ' done' : ''}`} />
            ))}
          </span>
          {today.next && (
            <span className="today-next">
              <span className={`today-ring p${today.next.priority}`} aria-hidden="true" />
              <span className="today-next-title">{today.next.title}</span>
              <span className="today-next-tag">Next</span>
            </span>
          )}
        </button>
      )}

      <div className="sidebar-label">
        <span>Library</span>
        <span className="sidebar-label-count">{itemCount}</span>
      </div>

      {searchResults !== null ? (
        renderResults(searchResults)
      ) : (
        <div
          ref={treeRef}
          role="tree"
          aria-label="Notes"
          className={`note-tree${dragOverId === ROOT ? ' drop-target-root' : ''}`}
          onDragOver={(e) => {
            e.preventDefault()
            setDragOverId(ROOT)
          }}
          onDragLeave={onTreeDragLeave}
          onDrop={(e) => handleDrop(e, '')}
        >
          {rows.length === 0 && creatingIn === null ? (
            <div className="sidebar-empty">
              Nothing in this library yet
              <span className="sidebar-empty-hint">
                Drop notes, documents or whole folders here to add them.
              </span>
            </div>
          ) : (
            rows.map(renderRow)
          )}

          {creatingIn === '' && (
            <NameInput
              defaultValue="New Folder"
              depth={0}
              label="New folder name"
              onCommit={commitCreateFolder}
              onCancel={() => setCreatingIn(null)}
            />
          )}
        </div>
      )}

      <div className="sidebar-footer">
        <span className="footer-avatar" aria-hidden="true">
          {initialsOf(name)}
        </span>
        <span className="footer-text">
          <span className="footer-name">{STORAGE_LABEL[storageKind]}</span>
          {/* Not a live region: the top bar's save indicator already announces
              changes, and two voices saying "Saving…" is one too many. */}
          <span className={`footer-status ${saveState}`}>
            <span className="footer-dot" aria-hidden="true" />
            {saveLabel}
          </span>
        </span>
        <OverflowMenu
          items={libraryMenu}
          label="Library actions"
          align="right"
          placement="above"
          Icon={Settings}
        />
      </div>
    </aside>
  )
}
