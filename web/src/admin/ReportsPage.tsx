import { useEffect, useRef, useState, type FormEvent } from 'react'
import {
  EMAILED_REPORT_STATUSES,
  REPORT_STATUSES,
  TERMINAL_REPORT_STATUSES,
  useContentReports,
  useSetContentHold,
  useSetReportStatus,
  type ContentReport,
  type ReportStatus,
} from './adminApi'
import { A, REPORT_REASON_LABELS, REPORT_STATUS_LABELS, REPORT_TYPE_LABELS } from './strings'

const field = 'border border-[var(--a-line)] bg-[var(--a-bg)] px-2 py-1 text-[var(--a-strong)]'
const button = 'min-h-8 border border-[var(--a-line)] px-3'

const statusTone: Record<ReportStatus, string> = {
  new: 'sev-fail',
  in_review: 'sev-warn',
  fixed: 'sev-ok',
  not_an_error: 'text-[var(--a-muted)]',
  duplicate: 'text-[var(--a-muted)]',
}

const typeLabel = (t: string) => REPORT_TYPE_LABELS[t] ?? t

function ageMinutes(iso: string, now: number): number {
  return Math.max(0, Math.floor((now - new Date(iso).getTime()) / 60_000))
}

/** The inline form that sets a report's status, with an optional note. */
function StatusForm({
  report,
  onDone,
}: {
  report: ContentReport
  onDone: () => void
}) {
  const setStatus = useSetReportStatus()
  const [status, setStatusValue] = useState<ReportStatus>(
    report.status === 'new' ? 'in_review' : report.status,
  )
  const [note, setNote] = useState('')
  const [reply, setReply] = useState('')
  const [allOpen, setAllOpen] = useState(true)
  const selectRef = useRef<HTMLSelectElement>(null)
  useEffect(() => selectRef.current?.focus(), [])

  const terminal = TERMINAL_REPORT_STATUSES.includes(status)
  const offerAllOpen = terminal && report.open_reporters > 1
  const emailed = EMAILED_REPORT_STATUSES.includes(status)
  const submit = (e: FormEvent) => {
    e.preventDefault()
    setStatus.mutate(
      {
        id: report.id,
        status,
        note: note.trim(),
        allOpen: offerAllOpen && allOpen,
        reply: emailed ? reply.trim() : '',
      },
      { onSuccess: onDone },
    )
  }
  const id = report.id
  return (
    <form
      onSubmit={submit}
      aria-label={A.reports.formFor(typeLabel(report.content_type), report.content_id)}
      className="mt-2 flex flex-col gap-2"
    >
      <label className="flex flex-col">
        <span className="admin-label">{A.reports.statusLabel}</span>
        <select
          ref={selectRef}
          value={status}
          onChange={e => setStatusValue(e.target.value as ReportStatus)}
          className={field}
        >
          {REPORT_STATUSES.map(s => (
            <option key={s} value={s}>{REPORT_STATUS_LABELS[s]}</option>
          ))}
        </select>
      </label>
      <label className="flex flex-col">
        <span className="admin-label">{A.reports.noteLabel}</span>
        <textarea
          value={note}
          onChange={e => setNote(e.target.value)}
          maxLength={500}
          rows={2}
          className={field}
        />
      </label>
      {emailed ? (
        <label className="flex flex-col">
          <span className="admin-label">{A.reports.replyLabel}</span>
          <textarea
            value={reply}
            onChange={e => setReply(e.target.value)}
            maxLength={500}
            rows={3}
            aria-describedby={`reply-hint-${id}`}
            className={field}
          />
          <span id={`reply-hint-${id}`} className="text-[12px] text-[var(--a-muted)]">
            {A.reports.replyHint} {A.reports.replyCount(reply.length)}
          </span>
        </label>
      ) : null}
      {offerAllOpen ? (
        <label className="flex items-center gap-2" htmlFor={`all-open-${id}`}>
          <input
            id={`all-open-${id}`}
            type="checkbox"
            checked={allOpen}
            onChange={e => setAllOpen(e.target.checked)}
          />
          <span>{A.reports.allOpen}</span>
        </label>
      ) : null}
      {setStatus.error ? <p className="sev-fail" role="alert">{setStatus.error.message}</p> : null}
      <span className="flex gap-2">
        <button type="submit" disabled={setStatus.isPending} className={`${button} text-[var(--a-info)]`}>
          {A.reports.save}
        </button>
        <button type="button" onClick={onDone} className={button}>
          {A.reports.cancel}
        </button>
      </span>
    </form>
  )
}

function ReportRow({ report, now }: { report: ContentReport; now: number }) {
  const hold = useSetContentHold()
  const [editing, setEditing] = useState(false)
  const setBtnRef = useRef<HTMLButtonElement>(null)
  const wasEditing = useRef(false)
  // Focus returns to the row's Set status button when its form closes.
  useEffect(() => {
    if (editing) wasEditing.current = true
    else if (wasEditing.current) {
      setBtnRef.current?.focus()
      wasEditing.current = false
    }
  }, [editing])

  const r = report
  const type = typeLabel(r.content_type)
  const heldLabel = r.on_hold ? A.reports.onHold : r.held ? A.reports.heldAuto : A.reports.notHeld
  return (
    <tr className="border-t border-[var(--a-line)] align-top">
      <td className="p-1">
        <span className="admin-strong">{type}</span>
        <span className="block break-all font-mono text-[12px]">{r.content_id}</span>
        {r.label ? <span className="block">{r.label}</span> : null}
        <span className="block text-[12px] text-[var(--a-muted)]">
          {[
            r.surface ? A.reports.surface(r.surface) : null,
            r.app_version ? A.reports.appVersion(r.app_version) : null,
            r.content_version ? A.reports.contentVersion(r.content_version) : null,
          ].filter(Boolean).join(', ')}
        </span>
      </td>
      <td className="p-1">
        <span className="admin-strong">{REPORT_REASON_LABELS[r.reason] ?? r.reason}</span>
        <span className="block whitespace-pre-wrap">
          {r.note ?? <span className="text-[var(--a-muted)]">{A.reports.noNote}</span>}
        </span>
      </td>
      <td className="p-1">{A.reports.reporters(r.reporters, r.open_reporters)}</td>
      <td className="p-1">
        <time dateTime={r.created_at} title={r.created_at.replace('T', ' ').slice(0, 16)}>
          {A.reports.age(ageMinutes(r.created_at, now))}
        </time>
      </td>
      <td className="p-1">
        <span className={statusTone[r.status]}>{REPORT_STATUS_LABELS[r.status] ?? r.status}</span>
        <span className="block text-[12px]">{heldLabel}</span>
        {r.resolved_at ? (
          <span className="block text-[12px] text-[var(--a-muted)]">
            {A.reports.resolvedBy(r.resolved_by, r.resolved_at.slice(0, 10))}
          </span>
        ) : null}
        {r.resolution_note ? <span className="block text-[12px]">{r.resolution_note}</span> : null}
        {r.public_reply ? (
          <span className="block text-[12px]">
            <span className="admin-label">{A.reports.publicReply}</span>
            <span className="block whitespace-pre-wrap">{r.public_reply}</span>
          </span>
        ) : null}
        {r.notify_result && A.reports.notify[r.notify_result] ? (
          <span className={`block text-[12px] ${r.notify_result === 'failed' ? 'sev-fail' : ''}`}>
            {A.reports.notify[r.notify_result]}
          </span>
        ) : null}
        {r.released_at ? (
          <span className="block text-[12px] text-[var(--a-muted)]">
            {A.reports.released(ageMinutes(r.released_at, now))}
          </span>
        ) : null}
      </td>
      <td className="p-1">
        <div role="group" aria-label={A.reports.actionsFor(type, r.content_id)} className="flex flex-wrap gap-2">
          {!editing ? (
            <button ref={setBtnRef} type="button" onClick={() => setEditing(true)} className={button}>
              {A.reports.setStatus}
            </button>
          ) : null}
          {/* A held item, by an admin or by enough reports, can be released:
              an admin checked it and it stays in. */}
          <button
            type="button"
            disabled={hold.isPending}
            aria-describedby={r.held ? `release-help-${r.id}` : undefined}
            onClick={() =>
              hold.mutate({ contentType: r.content_type, contentId: r.content_id, onHold: !r.held })
            }
            className={`${button} ${r.held ? '' : 'text-[var(--a-fail)]'}`}
          >
            {r.held ? A.reports.release : A.reports.putOnHold}
          </button>
        </div>
        {r.held ? (
          <p id={`release-help-${r.id}`} className="mt-1 max-w-[28ch] text-[12px] text-[var(--a-muted)]">
            {A.reports.releaseHelp}
          </p>
        ) : null}
        {hold.error ? <p className="sev-fail" role="alert">{hold.error.message}</p> : null}
        {editing ? <StatusForm report={r} onDone={() => setEditing(false)} /> : null}
      </td>
    </tr>
  )
}

export function ReportsPage() {
  const [status, setStatus] = useState<ReportStatus | ''>('new')
  const reports = useContentReports(status || undefined)
  const items = reports.data?.items ?? []
  const counts = reports.data?.counts
  const total = counts ? REPORT_STATUSES.reduce((sum, s) => sum + (counts[s] ?? 0), 0) : null
  // Ages are measured from the last fetch, which repeats every 30 seconds.
  const now = reports.dataUpdatedAt
  return (
    <div className="flex flex-col gap-2">
      <h1 className="admin-strong">{A.titles.reports}</h1>
      <p className="text-[var(--a-muted)]">{A.reports.intro}</p>
      <label className="flex items-center gap-2">
        <span className="admin-label">{A.reports.filterLabel}</span>
        <select
          value={status}
          onChange={e => setStatus(e.target.value as ReportStatus | '')}
          className={field}
        >
          <option value="">
            {A.reports.filterAll}{total != null ? ` ${A.reports.countSuffix(total)}` : ''}
          </option>
          {REPORT_STATUSES.map(s => (
            <option key={s} value={s}>
              {REPORT_STATUS_LABELS[s]}{counts ? ` ${A.reports.countSuffix(counts[s] ?? 0)}` : ''}
            </option>
          ))}
        </select>
      </label>
      {reports.error ? <p className="sev-fail" role="alert">{reports.error.message}</p> : null}
      {reports.isPending ? <p>{A.loading}</p> : null}
      {!reports.isPending && items.length === 0 ? (
        <p className="text-[var(--a-muted)]">{A.reports.empty}</p>
      ) : null}
      {items.length > 0 ? (
        <table className="admin-panel w-full">
          <thead>
            <tr className="admin-label text-left">
              <th scope="col" className="p-1">{A.reports.colItem}</th>
              <th scope="col" className="p-1">{A.reports.colReason}</th>
              <th scope="col" className="p-1">{A.reports.colReporters}</th>
              <th scope="col" className="p-1">{A.reports.colAge}</th>
              <th scope="col" className="p-1">{A.reports.colState}</th>
              <th scope="col" className="p-1">{A.reports.colActions}</th>
            </tr>
          </thead>
          <tbody>
            {items.map(r => <ReportRow key={r.id} report={r} now={now} />)}
          </tbody>
        </table>
      ) : null}
    </div>
  )
}
