import { describe, expect, it, vi } from 'vitest'
import { render, screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { axe } from 'vitest-axe'
import type { ContentReport } from './adminApi'

const m = vi.hoisted(() => ({
  listArg: 'unset' as string | undefined,
  setStatus: vi.fn((_a: unknown, o?: { onSuccess?: () => void }) => o?.onSuccess?.()),
  hold: vi.fn(),
}))

const base: ContentReport = {
  id: 'r1',
  created_at: new Date(Date.now() - 2 * 3600_000).toISOString(),
  content_type: 'question',
  content_id: '6f1c2a90-0000-5000-8000-000000000001',
  content_version: 'a1b2c3d4e5f6',
  surface: 'practice',
  reason: 'wrong_answer',
  note: 'The key says B but the article says C.',
  app_version: '1.3.5 (39)',
  priority: 'p0',
  status: 'new',
  resolution_note: null,
  resolved_at: null,
  resolved_by: null,
  reporters: 3,
  open_reporters: 2,
  on_hold: false,
  held: true,
  label: 'Which article of the Constitution creates Congress?',
}
const items: ContentReport[] = [
  base,
  {
    ...base,
    id: 'r2',
    created_at: new Date(Date.now() - 3 * 24 * 3600_000).toISOString(),
    content_type: 'vocabulary',
    content_id: 'filibuster',
    content_version: null,
    surface: 'vocabulary',
    reason: 'one_sided',
    note: null,
    reporters: 1,
    open_reporters: 1,
    on_hold: true,
    held: true,
    label: null,
  },
]

vi.mock('./adminApi', () => ({
  REPORT_STATUSES: ['new', 'in_review', 'fixed', 'not_an_error', 'duplicate'],
  TERMINAL_REPORT_STATUSES: ['fixed', 'not_an_error', 'duplicate'],
  useContentReports: (status?: string) => {
    m.listArg = status
    return {
      data: {
        items,
        counts: { new: 2, in_review: 1, fixed: 4, not_an_error: 0, duplicate: 0 },
      },
      dataUpdatedAt: Date.now(),
      isPending: false,
      error: null,
    }
  },
  useSetReportStatus: () => ({ mutate: m.setStatus, isPending: false, error: null }),
  useSetContentHold: () => ({ mutate: m.hold, isPending: false, error: null }),
}))

import { ReportsPage } from './ReportsPage'

const rowOf = (text: string) => screen.getByText(text).closest('tr') as HTMLElement

describe('ReportsPage', () => {
  it('shows each report with plain labels, newest first', () => {
    render(<ReportsPage />)
    const rows = screen.getAllByRole('row').slice(1)
    expect(rows).toHaveLength(2)
    const first = within(rows[0])
    expect(first.getByText('Question')).toBeInTheDocument()
    expect(first.getByText(base.content_id)).toBeInTheDocument()
    expect(first.getByText(base.label!)).toBeInTheDocument()
    expect(first.getByText('Wrong answer marked correct')).toBeInTheDocument()
    expect(first.getByText(base.note!)).toBeInTheDocument()
    expect(first.getByText('3 people, 2 open')).toBeInTheDocument()
    expect(first.getByText('2h')).toBeInTheDocument()
    expect(first.getByText(/Seen on practice, app 1\.3\.5 \(39\), version a1b2c3d4e5f6/)).toBeInTheDocument()
    expect(first.getByText('Held (2 or more open reports)')).toBeInTheDocument()
    const second = within(rows[1])
    expect(second.getByText('Vocabulary')).toBeInTheDocument()
    expect(second.getByText('Seems one-sided')).toBeInTheDocument()
    expect(second.getByText('No note.')).toBeInTheDocument()
    expect(second.getByText('3d')).toBeInTheDocument()
    expect(second.getByText('On hold')).toBeInTheDocument()
  })

  it('opens on new reports and filters by status, with counts', async () => {
    render(<ReportsPage />)
    expect(m.listArg).toBe('new')
    const filter = screen.getByLabelText(/^status$/i)
    expect(within(filter).getByRole('option', { name: 'All (7)' })).toBeInTheDocument()
    expect(within(filter).getByRole('option', { name: 'Fixed (4)' })).toBeInTheDocument()
    await userEvent.selectOptions(filter, 'fixed')
    expect(m.listArg).toBe('fixed')
    await userEvent.selectOptions(filter, '')
    expect(m.listArg).toBeUndefined()
  })

  it('sets a status with a note, closing the item\'s other open reports by default', async () => {
    m.setStatus.mockClear()
    render(<ReportsPage />)
    const row = rowOf(base.label!)
    const setButton = within(row).getByRole('button', { name: 'Set status' })
    await userEvent.click(setButton)
    const form = screen.getByRole('form', { name: `Set status for Question ${base.content_id}` })
    const select = within(form).getByLabelText(/new status/i)
    expect(select).toHaveFocus()
    // Not terminal: no offer to close the others.
    expect(within(form).queryByLabelText(/also close/i)).toBeNull()
    await userEvent.selectOptions(select, 'fixed')
    const allOpen = within(form).getByLabelText(/also close the other open reports/i)
    expect(allOpen).toBeChecked()
    await userEvent.type(within(form).getByLabelText(/resolution note/i), 'Key corrected to C.')
    await userEvent.click(within(form).getByRole('button', { name: 'Save' }))
    expect(m.setStatus.mock.calls[0][0]).toEqual({
      id: 'r1', status: 'fixed', note: 'Key corrected to C.', allOpen: true,
    })
    // The form closes and focus returns to the row's button.
    expect(screen.queryByRole('form')).toBeNull()
    expect(within(rowOf(base.label!)).getByRole('button', { name: 'Set status' })).toHaveFocus()
  })

  it('can leave the other open reports alone', async () => {
    m.setStatus.mockClear()
    render(<ReportsPage />)
    await userEvent.click(within(rowOf(base.label!)).getByRole('button', { name: 'Set status' }))
    const form = screen.getByRole('form')
    await userEvent.selectOptions(within(form).getByLabelText(/new status/i), 'not_an_error')
    await userEvent.click(within(form).getByLabelText(/also close/i))
    await userEvent.click(within(form).getByRole('button', { name: 'Save' }))
    expect(m.setStatus.mock.calls[0][0]).toEqual({
      id: 'r1', status: 'not_an_error', note: '', allOpen: false,
    })
  })

  it('never offers to close others when only one person has it open', async () => {
    render(<ReportsPage />)
    await userEvent.click(within(rowOf('filibuster')).getByRole('button', { name: 'Set status' }))
    const form = screen.getByRole('form')
    await userEvent.selectOptions(within(form).getByLabelText(/new status/i), 'fixed')
    expect(within(form).queryByLabelText(/also close/i)).toBeNull()
  })

  it('puts an item on hold and releases a held one', async () => {
    m.hold.mockClear()
    render(<ReportsPage />)
    await userEvent.click(within(rowOf(base.label!)).getByRole('button', { name: 'Put on hold' }))
    expect(m.hold).toHaveBeenCalledWith({
      contentType: 'question', contentId: base.content_id, onHold: true,
    })
    await userEvent.click(within(rowOf('filibuster')).getByRole('button', { name: 'Release' }))
    expect(m.hold).toHaveBeenCalledWith({
      contentType: 'vocabulary', contentId: 'filibuster', onHold: false,
    })
  })

  it('has no axe violations, with a status form open', async () => {
    const { container } = render(<div className="admin-root"><ReportsPage /></div>)
    await userEvent.click(within(rowOf(base.label!)).getByRole('button', { name: 'Set status' }))
    const results = await axe(container)
    expect(results.violations).toEqual([])
  })
})
