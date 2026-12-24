import { beforeEach, describe, expect, it, vi } from 'vitest'
import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import type { SwitchRow } from './adminApi'

const h = vi.hoisted(() => ({
  rows: [] as unknown[],
  mutate: vi.fn(),
  error: null as Error | null,
}))
vi.mock('./adminApi', () => ({
  useSwitches: () => ({ data: h.rows as SwitchRow[], error: null }),
  useSetSwitch: () => ({ mutate: h.mutate, isPending: false, error: h.error }),
}))

import { Switches } from './Switches'

beforeEach(() => {
  h.rows = [{ key: 'duel', enabled: true }, { key: 'live', enabled: false }]
  h.mutate.mockClear()
  h.error = null
})

describe('Switches', () => {
  it('asks before turning something off, and can be cancelled', async () => {
    render(<Switches />)
    await userEvent.click(screen.getByRole('button', { name: 'Turn Duel off' }))
    expect(h.mutate).not.toHaveBeenCalled()
    await userEvent.click(screen.getByRole('button', { name: 'Cancel' }))
    expect(h.mutate).not.toHaveBeenCalled()
    await userEvent.click(screen.getByRole('button', { name: 'Turn Duel off' }))
    await userEvent.click(screen.getByRole('button', { name: 'Turn off for everyone' }))
    expect(h.mutate).toHaveBeenCalledExactlyOnceWith({ key: 'duel', enabled: false })
  })

  it('turns something back on in one step', async () => {
    render(<Switches />)
    await userEvent.click(screen.getByRole('button', { name: 'Turn Live sessions on' }))
    expect(h.mutate).toHaveBeenCalledExactlyOnceWith({ key: 'live', enabled: true })
  })

  it('says which are on and off, and shows a failure', () => {
    h.error = new Error('That did not save.')
    render(<Switches />)
    expect(screen.getByText('Duel').parentElement).toHaveTextContent('DuelOn')
    expect(screen.getByText('Live sessions').parentElement).toHaveTextContent('Live sessionsOff')
    expect(screen.getByRole('alert')).toHaveTextContent('That did not save.')
  })
})
