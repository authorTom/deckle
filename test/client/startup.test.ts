// @vitest-environment jsdom

// Startup must never sit on "Loading…" for good: each local step it waits on
// has a time limit, and a step that runs out falls through to a screen the
// person can act on.

import { renderHook, waitFor } from '@testing-library/react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

const handleStore = vi.hoisted(() => ({ load: vi.fn() }))
vi.mock('../../src/db/notes', async (original) => ({
  ...(await original<typeof import('../../src/db/notes')>()),
  loadLibraryHandle: () => handleStore.load(),
}))

const { STARTUP_STEP_MS, useNotes } = await import('../../src/hooks/useNotes')

const never = () => new Promise<never>(() => {})
const LIMIT = { timeout: STARTUP_STEP_MS + 2000 }

describe('startup when the browser stops answering', () => {
  beforeEach(() => {
    // A Chromium-like browser: the folder picker exists, so the remembered
    // folder is looked up.
    ;(window as unknown as { showDirectoryPicker: unknown }).showDirectoryPicker = async () => null
    vi.spyOn(console, 'warn').mockImplementation(() => {})
  })
  afterEach(() => {
    delete (window as unknown as { showDirectoryPicker?: unknown }).showDirectoryPicker
    vi.restoreAllMocks()
  })

  it('offers to choose a library when the remembered one never loads', async () => {
    handleStore.load.mockImplementation(never)
    const { result } = renderHook(() => useNotes())
    expect(result.current.status).toBe('loading')
    await waitFor(() => expect(result.current.status).toBe('no-library'), LIMIT)
    expect(console.warn).toHaveBeenCalledWith(expect.stringContaining('reading the remembered library'))
  }, 10_000)

  it('asks to reconnect when the folder’s permission check never answers', async () => {
    const handle = { kind: 'directory', name: 'Notes', queryPermission: never }
    handleStore.load.mockResolvedValue(handle)
    const { result } = renderHook(() => useNotes())
    await waitFor(() => expect(result.current.status).toBe('needs-permission'), LIMIT)
    expect(console.warn).toHaveBeenCalledWith(expect.stringContaining('checking access to the library folder'))
  }, 10_000)
})
