import { lazy, Suspense, useCallback, useEffect, useState } from 'react'
import { FilePlus, Upload } from 'lucide-react'
import type { Editor as TiptapEditor } from '@tiptap/react'
import TopBar from './TopBar'
import Toolbar from './Toolbar'
import NoteTabs from './NoteTabs'
import EditorSkeleton from './EditorSkeleton'
import type { AssetFile, LibraryFile, NoteFile } from '../fs/library'
import type { ActivityEvent } from '../activity/activity'
import type { Pane, SaveState } from '../hooks/useNotes'
import type { Backlink } from '../lib/wikilinks'
import type { EnterFrom, FlightOrigin } from '../lib/motion'
import type { Theme } from '../hooks/useTheme'
import { PHONE_QUERY, useMediaQuery } from '../hooks/useMediaQuery'

// The editor is most of the app's weight — ProseMirror, TipTap, a Markdown
// parser — and none of it is needed to show the library, a file, or the gate.
// So it, and the file viewer, arrive as chunks of their own: fetched in idle
// time once the workspace is up (see the effect below), and waited for behind
// the note-shaped skeleton if someone opens a note sooner than that.
const loadEditorPane = () => import('./EditorPane')
const loadFileViewer = () => import('./FileViewer')
const EditorPane = lazy(loadEditorPane)
const FileViewer = lazy(loadFileViewer)

interface WorkspaceProps {
  /** Every note and file, for wikilinks — which may point at either. */
  notes: LibraryFile[]
  /** The tab strip: notes and files, in order. */
  openNotes: LibraryFile[]
  activeNote: NoteFile | null
  /** The primary pane's file, when its tab is a file rather than a note. */
  activeAsset: AssetFile | null
  activeContent: string | null
  splitNote: NoteFile | null
  splitAsset: AssetFile | null
  splitContent: string | null
  /** Read a file's bytes from the library. */
  readFile: (id: string) => Promise<Blob>
  /** The newest thing an agent did to a path, for a file's provenance line. */
  provenanceFor: (id: string) => ActivityEvent | null
  onDeleteFile: (id: string) => void
  onDownloadFile: (id: string) => void
  focusedPane: Pane
  onFocusPane: (pane: Pane) => void
  backlinks: Backlink[]
  splitBacklinks: Backlink[]
  saveState: SaveState
  saveError: string | null
  lastSavedAt: number | null
  isDirty: (id: string) => boolean
  /** The library has no notes at all — show the first-run state in the panes. */
  libraryEmpty: boolean
  /** Note created moments ago, for the ink bloom and the wet-ink tab. */
  justCreatedId: string | null
  /** Note restored moments ago: wet ink, but no bloom — it was placed, not made. */
  justPlacedId: string | null
  /** Where the current switch was triggered from, for the title flight. */
  flightFrom: FlightOrigin | null
  enterFrom?: EnterFrom

  onSelectTab: (id: string, origin: FlightOrigin | null) => void
  onCloseTab: (id: string) => void
  onCloseOtherTabs: (id: string) => void
  onReorderTabs: (id: string, toIndex: number) => void
  onToggleSplit: () => void
  onCloseSplit: () => void

  onContentChange: (noteId: string, markdown: string) => void
  /** Leaving a note is the moment it may take its name from its first heading. */
  onLeaveNote: (noteId: string, markdown: string) => void
  /** Save files pasted, dropped or picked into a note, beside it. */
  onAttachFiles: (noteId: string, files: File[]) => Promise<string[]>
  /** Veto for a pane taking the caret at mount (see EditorPane). */
  shouldClaimFocus: () => boolean
  onOpenNote: (id: string) => void
  onTitleCommit: (noteId: string, title: string) => void
  /** Show the fixed formatting toolbar on a desktop (it always shows on a phone). */
  showToolbar: boolean
  onNew: () => void
  onSaveMarkdown: () => void
  onExportPdf: () => void
  /** Ask where the focused note (or file) should live. */
  onMoveNote: (noteId: string) => void
  onOpenHistory: () => void
  onToggleSidebar: () => void
  onToggleFocus: () => void
  onOpenPalette: () => void
  onOpenActivity: () => void
  activityUnseen: number
  onOpenTrash: () => void
  onOpenImport: () => void
  onOpenExport: () => void
  onOpenAppearance: () => void
  onOpenAbout: () => void
  onAddTask: (text: string) => void
  onAddBookmark: () => void
  /** The editor belonging to whichever pane has focus, for the palette. */
  onFocusedEditorChange: (editor: TiptapEditor | null) => void
  theme: Theme
  onToggleTheme: (e: React.MouseEvent) => void
}

/**
 * What a brand-new library opens on — no notes and no files.
 *
 * Lives inside the panes rather than over the whole app: it used to be an
 * opaque overlay across `.app`, which covered the sidebar it was telling you
 * to use — while `pointer-events: none` left that hidden sidebar clickable.
 * Here the note list stays visible beside it, so "bring in Markdown" points at
 * something the reader can actually see.
 */
function EmptyLibrary({
  onNew,
  onImport,
}: {
  onNew: () => void
  onImport: () => void
}) {
  return (
    <div className="empty-state">
      <h2>Nothing here yet</h2>
      <p>
        Start a note, or bring in what you already have — Markdown, PDFs,
        spreadsheets, images, a whole folder or a ZIP. Nested folders keep their
        structure and nothing is overwritten. An agent connected to this library
        adds its work here as it goes.
      </p>
      <div className="empty-actions">
        <button type="button" className="btn-primary" onClick={onNew}>
          <FilePlus size={18} />
          New note
        </button>
        <button type="button" className="btn-secondary" onClick={onImport}>
          <Upload size={16} />
          Import files…
        </button>
      </div>
    </div>
  )
}

/**
 * Everything to the right of the sidebar: title chrome, the tab strip, one
 * shared formatting toolbar, and one or two editor panes.
 *
 * The toolbar lives here rather than inside each pane so a split shows one set
 * of formatting controls, bound to whichever pane the user last touched.
 */
export default function Workspace({
  notes,
  openNotes,
  activeNote,
  activeAsset,
  activeContent,
  splitNote,
  splitAsset,
  splitContent,
  readFile,
  provenanceFor,
  onDeleteFile,
  onDownloadFile,
  focusedPane,
  onFocusPane,
  backlinks,
  splitBacklinks,
  saveState,
  saveError,
  lastSavedAt,
  isDirty,
  libraryEmpty,
  justCreatedId,
  justPlacedId,
  flightFrom,
  enterFrom,
  onSelectTab,
  onCloseTab,
  onCloseOtherTabs,
  onReorderTabs,
  onToggleSplit,
  onCloseSplit,
  onContentChange,
  onLeaveNote,
  onAttachFiles,
  shouldClaimFocus,
  onOpenNote,
  onTitleCommit,
  showToolbar,
  onNew,
  onSaveMarkdown,
  onExportPdf,
  onMoveNote,
  onOpenHistory,
  onToggleSidebar,
  onToggleFocus,
  onOpenPalette,
  onOpenActivity,
  activityUnseen,
  onOpenTrash,
  onOpenImport,
  onOpenExport,
  onOpenAppearance,
  onOpenAbout,
  onAddTask,
  onAddBookmark,
  onFocusedEditorChange,
  theme,
  onToggleTheme,
}: WorkspaceProps) {
  const [primaryEditor, setPrimaryEditor] = useState<TiptapEditor | null>(null)
  const [splitEditor, setSplitEditor] = useState<TiptapEditor | null>(null)

  const focusPrimary = useCallback(() => onFocusPane('primary'), [onFocusPane])
  const focusSplit = useCallback(() => onFocusPane('split'), [onFocusPane])

  const splitItem: LibraryFile | null = splitNote ?? splitAsset
  const activeItem: LibraryFile | null = activeNote ?? activeAsset
  const inSplit = focusedPane === 'split' && splitItem !== null
  const focusedItem = inSplit ? splitItem : activeItem
  // Only a note has an editor for the toolbar and the palette to drive.
  const focusedEditor = inSplit
    ? splitNote
      ? splitEditor
      : null
    : activeNote
      ? primaryEditor
      : null

  useEffect(() => {
    onFocusedEditorChange(focusedEditor)
  }, [focusedEditor, onFocusedEditorChange])

  // Fetch the editor and the file viewer once the page has settled, so the
  // first note opens without a wait — and so the service worker has them for
  // offline use. Idle time where the browser has it; a short timer where not.
  useEffect(() => {
    const preload = () => {
      void loadEditorPane()
      void loadFileViewer()
    }
    if ('requestIdleCallback' in window) {
      const id = window.requestIdleCallback(preload, { timeout: 2000 })
      return () => window.cancelIdleCallback(id)
    }
    const id = setTimeout(preload, 300)
    return () => clearTimeout(id)
  }, [])

  const split = splitItem !== null
  const phone = useMediaQuery(PHONE_QUERY)

  // A note's images come from the library; a missing one shows as missing.
  const loadFile = useCallback(
    (path: string) => readFile(path).catch(() => null),
    [readFile],
  )

  return (
    <div className="main">
      <TopBar
        tabs={
          <NoteTabs
            notes={openNotes}
            activeId={activeNote?.id ?? null}
            splitId={splitNote?.id ?? null}
            onSelect={onSelectTab}
            onClose={onCloseTab}
            onCloseOthers={onCloseOtherTabs}
            onReorder={onReorderTabs}
            isDirty={isDirty}
            justCreatedId={justCreatedId}
            justPlacedId={justPlacedId}
          />
        }
        onNew={onNew}
        onSaveMarkdown={onSaveMarkdown}
        onExportPdf={onExportPdf}
        onMoveNote={() => focusedItem && onMoveNote(focusedItem.id)}
        onDownloadFile={() => focusedItem && onDownloadFile(focusedItem.id)}
        onOpenHistory={onOpenHistory}
        onToggleSidebar={onToggleSidebar}
        onToggleFocus={onToggleFocus}
        onOpenPalette={onOpenPalette}
        onOpenActivity={onOpenActivity}
        activityUnseen={activityUnseen}
        onOpenTrash={onOpenTrash}
        onOpenImport={onOpenImport}
        onOpenExport={onOpenExport}
        onOpenAppearance={onOpenAppearance}
        onOpenAbout={onOpenAbout}
        onToggleSplit={onToggleSplit}
        isSplit={split}
        saveState={saveState}
        saveError={saveError}
        lastSavedAt={lastSavedAt}
        theme={theme}
        onToggleTheme={onToggleTheme}
        focusedKind={focusedItem ? (focusedItem.kind === 'file' ? 'note' : 'file') : null}
      />

      {/* Off by default on a desktop (the bubble menu and the palette cover
          formatting); always there on a phone, where it rides the keyboard. */}
      {focusedEditor && (showToolbar || phone) && <Toolbar editor={focusedEditor} />}

      <div className={`panes${split ? ' split' : ''}`}>
        <Suspense fallback={<EditorSkeleton />}>
        {libraryEmpty ? (
          <EmptyLibrary onNew={onNew} onImport={onOpenImport} />
        ) : activeAsset ? (
          <FileViewer
            key={activeAsset.id}
            file={activeAsset}
            load={readFile}
            focused={focusedPane === 'primary' || !split}
            paneLabel={split ? activeAsset.title : undefined}
            onFocusPane={focusPrimary}
            backlinks={backlinks}
            onOpenNote={onOpenNote}
            provenance={provenanceFor(activeAsset.id)}
            onMove={() => onMoveNote(activeAsset.id)}
            onDelete={() => onDeleteFile(activeAsset.id)}
            onRename={onTitleCommit}
          />
        ) : activeNote && activeContent !== null ? (
          <EditorPane
            key={activeNote.id}
            noteId={activeNote.id}
            content={activeContent}
            notes={notes}
            loadFile={loadFile}
            backlinks={backlinks}
            focused={focusedPane === 'primary' || !split}
            isNew={activeNote.id === justCreatedId}
            flightFrom={flightFrom}
            enterFrom={enterFrom}
            paneLabel={split ? activeNote.title : undefined}
            onFocusPane={focusPrimary}
            onContentChange={onContentChange}
            onLeaveNote={onLeaveNote}
            onAttachFiles={onAttachFiles}
            shouldClaimFocus={shouldClaimFocus}
            onOpenNote={onOpenNote}
            onAddTask={onAddTask}
            onAddBookmark={onAddBookmark}
            onEditorReady={setPrimaryEditor}
            onRename={onTitleCommit}
          />
        ) : (
          <EditorSkeleton />
        )}
        </Suspense>

        {split && (
          <>
            <div className="pane-divider" aria-hidden="true" />
            <Suspense fallback={<EditorSkeleton />}>
            {splitAsset ? (
              <FileViewer
                key={`split-${splitAsset.id}`}
                file={splitAsset}
                load={readFile}
                focused={focusedPane === 'split'}
                paneLabel={splitAsset.title}
                onClosePane={onCloseSplit}
                onFocusPane={focusSplit}
                backlinks={splitBacklinks}
                onOpenNote={onOpenNote}
                provenance={provenanceFor(splitAsset.id)}
                onMove={() => onMoveNote(splitAsset.id)}
                onDelete={() => onDeleteFile(splitAsset.id)}
                onRename={onTitleCommit}
              />
            ) : splitNote && splitContent !== null ? (
              <EditorPane
                key={`split-${splitNote.id}`}
                noteId={splitNote.id}
                content={splitContent}
                notes={notes}
                loadFile={loadFile}
                backlinks={splitBacklinks}
                focused={focusedPane === 'split'}
                paneLabel={splitNote.title}
                onClosePane={onCloseSplit}
                onFocusPane={focusSplit}
                onContentChange={onContentChange}
                onLeaveNote={onLeaveNote}
                onAttachFiles={onAttachFiles}
                shouldClaimFocus={shouldClaimFocus}
                onOpenNote={onOpenNote}
                onAddTask={onAddTask}
                onAddBookmark={onAddBookmark}
                onEditorReady={setSplitEditor}
                onRename={onTitleCommit}
              />
            ) : (
              <EditorSkeleton />
            )}
            </Suspense>
          </>
        )}
      </div>
    </div>
  )
}
