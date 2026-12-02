import type { ReactNode } from 'react'
import {
  Activity,
  Columns2,
  Download,
  FileDown,
  FileText,
  FolderInput,
  History,
  Info,
  Maximize2,
  Menu,
  Moon,
  Package,
  Palette,
  Plus,
  Search,
  Sun,
  Trash,
  Upload,
} from 'lucide-react'
import OverflowMenu, { type MenuItem } from './OverflowMenu'
import SaveIndicator from './SaveIndicator'
import type { SaveState } from '../hooks/useNotes'
import type { Theme } from '../hooks/useTheme'
import { MOD_KEY } from '../lib/platform'



interface TopBarProps {
  /** The open-note tabs, which take the middle of the bar. */
  tabs: ReactNode
  onNew: () => void
  onSaveMarkdown: () => void
  onExportPdf: () => void
  /** Open the dialog that files this note in another folder. */
  onMoveNote: () => void
  /** Download the focused file that isn't a note, as it is. */
  onDownloadFile: () => void
  onOpenHistory: () => void
  onToggleSidebar: () => void
  onToggleFocus: () => void
  onOpenPalette: () => void
  /** Open the agent activity feed. */
  onOpenActivity: () => void
  /** Changes agents made since the person last looked. */
  activityUnseen: number
  onOpenTrash: () => void
  onOpenImport: () => void
  onOpenExport: () => void
  onOpenAppearance: () => void
  /** Open the About box — what this is, and which version. */
  onOpenAbout: () => void
  onToggleSplit: () => void
  isSplit: boolean
  saveState: SaveState
  saveError: string | null
  lastSavedAt: number | null
  theme: Theme
  onToggleTheme: (e: React.MouseEvent) => void
  /** What the focused tab holds: a note, some other file, or nothing. */
  focusedKind: 'note' | 'file' | null
}

/**
 * The one header inside the note's sheet: the open tabs, then the few controls
 * that act on the note — activity, split, and a named menu for the rest.
 *
 * The file's name used to live here as a field. The tabs now show the name,
 * and renaming happens in the breadcrumb above the note (FileNameField).
 * Search and New note are the sidebar's on a desktop; they show here only
 * where the sidebar is a drawer, so the bar never repeats what sits beside it.
 */
export default function TopBar({
  tabs,
  onNew,
  onSaveMarkdown,
  onExportPdf,
  onMoveNote,
  onDownloadFile,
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
  onToggleSplit,
  isSplit,
  saveState,
  saveError,
  lastSavedAt,
  theme,
  onToggleTheme,
  focusedKind,
}: TopBarProps) {
  const hasNote = focusedKind === 'note'
  const hasItem = focusedKind !== null

  const menuItems: MenuItem[] = [
    {
      id: 'split',
      label: isSplit ? 'Close split view' : 'Split editor',
      Icon: Columns2,
      hint: `${MOD_KEY} \\`,
      run: onToggleSplit,
    },
    {
      id: 'focus',
      label: 'Focus mode',
      Icon: Maximize2,
      hint: `${MOD_KEY} ⇧ F`,
      run: onToggleFocus,
    },
    {
      id: 'theme',
      label: theme === 'dark' ? 'Light mode' : 'Dark mode',
      Icon: theme === 'dark' ? Sun : Moon,
      run: () =>
        onToggleTheme({
          clientX: window.innerWidth - 40,
          clientY: 40,
        } as React.MouseEvent),
    },
    {
      id: 'appearance',
      label: 'Appearance & themes…',
      Icon: Palette,
      run: onOpenAppearance,
    },
    {
      id: 'move',
      label: 'Move to another folder…',
      Icon: FolderInput,
      disabled: !hasItem,
      separated: true,
      run: onMoveNote,
    },
    {
      id: 'history',
      label: 'Version history',
      Icon: History,
      disabled: !hasNote,
      run: onOpenHistory,
    },
    focusedKind === 'file'
      ? {
          id: 'download-file',
          label: 'Download this file',
          Icon: Download,
          run: onDownloadFile,
        }
      : {
          id: 'download-md',
          label: 'Download a copy (.md)',
          Icon: FileText,
          disabled: !hasNote,
          run: onSaveMarkdown,
        },
    {
      id: 'export-pdf',
      label: 'Export to PDF',
      Icon: FileDown,
      disabled: !hasNote,
      run: onExportPdf,
    },
    {
      id: 'import',
      label: 'Import files…',
      Icon: Upload,
      separated: true,
      run: onOpenImport,
    },
    {
      id: 'export-zip',
      label: 'Export library as ZIP…',
      Icon: Package,
      run: onOpenExport,
    },
    {
      id: 'trash',
      label: 'Recycle Bin',
      Icon: Trash,
      separated: true,
      run: onOpenTrash,
    },
    {
      id: 'about',
      label: 'About Deckle',
      Icon: Info,
      run: onOpenAbout,
    },
  ]

  return (
    <div className="topbar">
      <button
        type="button"
        className="icon-btn hamburger"
        onClick={onToggleSidebar}
        aria-label="Toggle notes list"
      >
        <Menu size={20} />
      </button>

      <div className="topbar-tabs">{tabs}</div>

      {/* Everything after the tabs, as one group, so it stays pinned right
          when a narrow bar puts the tabs on a row of their own. */}
      <div className="topbar-end">
        <SaveIndicator
          state={saveState}
          error={saveError}
          lastSavedAt={lastSavedAt}
        />

        <button
          type="button"
          className="icon-btn palette-trigger"
          onClick={onOpenPalette}
          title={`Command palette (${MOD_KEY}+K)`}
          aria-keyshortcuts="Control+K Meta+K"
        >
          <Search size={16} />
          <span className="visually-hidden">Search &amp; commands</span>
        </button>

        <div className="topbar-actions">
          <button
            type="button"
            className="icon-btn topbar-new"
            onClick={onNew}
            title="New note"
            aria-label="New note"
          >
            <Plus size={20} />
          </button>
          <button
            type="button"
            className="icon-btn activity-trigger"
            onClick={onOpenActivity}
            title={
              activityUnseen
                ? `Activity — ${activityUnseen} new ${activityUnseen === 1 ? 'change' : 'changes'} by agents`
                : 'Activity'
            }
            aria-label={activityUnseen ? `Activity, ${activityUnseen} new` : 'Activity'}
          >
            <Activity size={18} />
            {activityUnseen > 0 && (
              <span className="icon-btn-count" aria-hidden="true">
                {activityUnseen > 99 ? '99+' : activityUnseen}
              </span>
            )}
          </button>
          <button
            type="button"
            className={`icon-btn topbar-split${isSplit ? ' active' : ''}`}
            onClick={onToggleSplit}
            title={`Split editor (${MOD_KEY}+\\)`}
            aria-label="Split editor"
            aria-pressed={isSplit}
          >
            <Columns2 size={18} />
          </button>
          <OverflowMenu items={menuItems} />
        </div>
      </div>
    </div>
  )
}
