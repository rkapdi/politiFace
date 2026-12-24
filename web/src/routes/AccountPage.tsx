import { useState, type FormEvent } from 'react'
import * as Dialog from '@radix-ui/react-dialog'
import { useSession } from '../auth/SessionProvider'
import { supabase } from '../lib/supabase'
import {
  useCohortCoFaculty,
  useDeleteAccount,
  useDeletionBlockers,
  useMyProfile,
  useTransferOwnership,
  useUpdateMyProfile,
  type DeletionBlocker,
} from '../lib/api'
import { S } from '../lib/strings'
import { Alert, Button, Card, fieldClass } from '../components/ui'
import { SkeletonTable } from '../components/Skeleton'
import { ThemePicker } from '../components/ThemePicker'

function ProfileSection({ userId }: { userId: string }) {
  const profile = useMyProfile(userId)
  const update = useUpdateMyProfile()
  const [saved, setSaved] = useState(false)

  if (profile.isPending) return <SkeletonTable rows={2} />
  if (profile.error) return <Alert tone="error">{profile.error.message}</Alert>

  const submit = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    const data = new FormData(e.currentTarget)
    setSaved(false)
    update.mutate(
      {
        handle: String(data.get('handle') ?? '').trim(),
        school: String(data.get('school') ?? '').trim(),
      },
      { onSuccess: () => setSaved(true) },
    )
  }

  return (
    <form onSubmit={submit} className="flex flex-col gap-4">
      <div>
        <label
          htmlFor="account-handle"
          className="block text-[13px] font-semibold text-ink-2"
        >
          {S.account.displayName}
        </label>
        <p className="text-xs text-ink-3">{S.account.displayNameHint}</p>
        <input
          id="account-handle"
          name="handle"
          required
          minLength={3}
          maxLength={30}
          defaultValue={profile.data.handle}
          className={`${fieldClass} mt-1.5 w-full`}
        />
      </div>
      <div>
        <label
          htmlFor="account-school"
          className="block text-[13px] font-semibold text-ink-2"
        >
          {S.account.school}
        </label>
        <input
          id="account-school"
          name="school"
          maxLength={120}
          defaultValue={profile.data.school ?? ''}
          className={`${fieldClass} mt-1.5 w-full`}
        />
      </div>
      <div className="flex items-center gap-3">
        <Button type="submit" disabled={update.isPending}>
          {S.common.save}
        </Button>
        {saved ? (
          <span role="status" className="text-sm text-ink-2">
            {S.account.saved}
          </span>
        ) : null}
      </div>
      {update.error ? <Alert tone="error">{update.error.message}</Alert> : null}
    </form>
  )
}

function EmailSection({ email }: { email: string }) {
  const [editing, setEditing] = useState(false)
  const [pending, setPending] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const submit = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault()
    const next = String(new FormData(e.currentTarget).get('email') ?? '').trim()
    setBusy(true)
    setError(null)
    // Only a clear no stops the change; Supabase still checks the rest.
    const { data: allowed } = await supabase.rpc('can_use_email' as never, {
      p_email: next,
    } as never)
    if (allowed === false) {
      setBusy(false)
      setError(S.account.personalEmail)
      return
    }
    const { error } = await supabase.auth.updateUser({ email: next })
    setBusy(false)
    if (error) {
      setError(S.errors.generic)
      return
    }
    setEditing(false)
    setPending(true)
  }

  return (
    <div className="flex flex-col gap-3">
      <p className="text-sm text-ink-2">
        Signed in as <b className="text-ink">{email}</b>
      </p>
      {pending ? <Alert tone="info">{S.account.emailPending}</Alert> : null}
      {editing ? (
        <form onSubmit={submit} className="flex flex-wrap items-end gap-2">
          <label className="flex min-w-0 flex-1 flex-col gap-1.5 text-[13px] font-semibold text-ink-2">
            {S.account.newEmail}
            <input
              name="email"
              type="email"
              required
              autoComplete="email"
              className={fieldClass}
            />
          </label>
          <Button type="submit" disabled={busy}>
            {S.account.changeEmail}
          </Button>
          <Button type="button" variant="ghost" onClick={() => setEditing(false)}>
            {S.common.cancel}
          </Button>
        </form>
      ) : (
        <div>
          <Button variant="ghost" onClick={() => setEditing(true)}>
            {S.account.changeEmail}
          </Button>
        </div>
      )}
      {error ? <Alert tone="error">{error}</Alert> : null}
    </div>
  )
}

function SessionsSection() {
  const [busy, setBusy] = useState(false)
  const signOutEverywhere = async () => {
    setBusy(true)
    // Revokes every refresh token, this device's included; RequireAuth then
    // routes to the sign-in screen.
    await supabase.auth.signOut({ scope: 'global' })
  }
  return (
    <div>
      <Button variant="ghost" onClick={() => void signOutEverywhere()} disabled={busy}>
        {S.account.signOutEverywhere}
      </Button>
      <p className="mt-2 text-xs text-ink-3">
        {S.account.signOutEverywhereHint}
      </p>
    </div>
  )
}

function BlockedClassRow({
  blocker,
  userId,
}: {
  blocker: DeletionBlocker
  userId: string
}) {
  const coFaculty = useCohortCoFaculty(blocker.cohort_id, userId)
  const transfer = useTransferOwnership()
  const [target, setTarget] = useState('')

  return (
    <li className="flex flex-wrap items-end gap-3 rounded-lg bg-raised p-3.5">
      <span className="self-center text-sm font-bold text-ink">{blocker.name}</span>
      {coFaculty.data && coFaculty.data.length > 0 ? (
        <>
          <label className="flex flex-col gap-1.5 text-[13px] font-semibold text-ink-2">
            {S.account.transferTo}
            <select
              value={target}
              onChange={e => setTarget(e.target.value)}
              className={fieldClass}
            >
              <option value="">Choose</option>
              {coFaculty.data.map(f => (
                <option key={f.user_id} value={f.user_id}>
                  {f.display}
                </option>
              ))}
            </select>
          </label>
          <Button
            variant="ghost"
            disabled={target === '' || transfer.isPending}
            onClick={() =>
              transfer.mutate({ cohortId: blocker.cohort_id, newOwner: target })
            }
          >
            {S.account.transferOwnership}
          </Button>
        </>
      ) : (
        <span className="text-sm text-ink-3">{S.account.noCoFaculty}</span>
      )}
      {transfer.error ? (
        <Alert tone="error">{transfer.error.message}</Alert>
      ) : null}
    </li>
  )
}

function DangerSection({ userId }: { userId: string }) {
  const blockers = useDeletionBlockers()
  const del = useDeleteAccount()
  const [open, setOpen] = useState(false)
  const [confirm, setConfirm] = useState('')

  if (blockers.isPending) return <SkeletonTable rows={1} />
  if (blockers.error) {
    return <Alert tone="error">{blockers.error.message}</Alert>
  }

  const blocked = blockers.data ?? []
  if (blocked.length > 0) {
    return (
      <div className="flex flex-col gap-2">
        <Alert tone="info">{S.account.blockedIntro}</Alert>
        <ul className="flex flex-col gap-2">
          {blocked.map(b => (
            <BlockedClassRow key={b.cohort_id} blocker={b} userId={userId} />
          ))}
        </ul>
      </div>
    )
  }

  const erase = () => {
    del.mutate(undefined, {
      onSuccess: () => {
        // The auth user is gone server-side; drop the local session too.
        void supabase.auth.signOut().catch(() => undefined)
      },
    })
  }

  return (
    <div className="flex flex-col gap-3">
      <p className="text-sm text-ink-2">{S.account.deleteWarning}</p>
      <div>
        <Button variant="danger" onClick={() => setOpen(true)}>
          {S.account.deleteAccount}
        </Button>
      </div>
      <Dialog.Root
        open={open}
        onOpenChange={o => {
          setOpen(o)
          if (!o) setConfirm('')
        }}
      >
        <Dialog.Portal>
          <Dialog.Overlay className="fixed inset-0 bg-scrim" />
          <Dialog.Content className="fixed left-1/2 top-1/2 w-[min(28rem,90vw)] -translate-x-1/2 -translate-y-1/2 rounded-xl bg-pop p-5 shadow-pop ring-1 ring-line-strong">
            <Dialog.Title className="text-base font-semibold text-ink">
              {S.account.deleteAccount}
            </Dialog.Title>
            <Dialog.Description className="mt-1 text-sm text-ink-3">
              {S.account.deleteWarning}
            </Dialog.Description>
            <label
              htmlFor="delete-confirm"
              className="mt-3 block text-sm font-medium text-ink-2"
            >
              {S.account.deleteConfirmPrompt}
            </label>
            <input
              id="delete-confirm"
              value={confirm}
              onChange={e => setConfirm(e.target.value)}
              className="mt-1 w-full rounded-md border border-field-line bg-field text-ink px-3 py-2 text-sm"
            />
            {del.error ? (
              <div className="mt-2">
                <Alert tone="error">{del.error.message}</Alert>
              </div>
            ) : null}
            <div className="mt-4 flex justify-end gap-2">
              <Button variant="ghost" onClick={() => setOpen(false)}>
                {S.common.cancel}
              </Button>
              <Button
                variant="danger"
                disabled={confirm !== 'DELETE' || del.isPending}
                onClick={erase}
              >
                {S.account.deleteAccount}
              </Button>
            </div>
          </Dialog.Content>
        </Dialog.Portal>
      </Dialog.Root>
    </div>
  )
}

export function AccountPage() {
  const { session } = useSession()
  const userId = session?.user.id ?? ''
  const email = session?.user.email ?? ''

  const heading = 'mb-3 text-base font-bold text-ink'
  return (
    <div className="mx-auto flex max-w-5xl flex-col gap-3">
      <div className="flex min-h-[52px] items-center px-2">
        <h1 className="text-[28px] font-bold leading-tight tracking-[-0.03em] text-ink">
          {S.account.title}
        </h1>
      </div>
      <div className="grid items-start gap-3 lg:grid-cols-2">
        <div className="flex flex-col gap-3">
          <Card>
            <h2 className={heading}>{S.account.profileHeading}</h2>
            <ProfileSection userId={userId} />
          </Card>
          <Card>
            <h2 className={heading}>{S.account.emailHeading}</h2>
            <EmailSection email={email} />
          </Card>
        </div>
        <div className="flex flex-col gap-3">
          <Card>
            <h2 className="text-base font-bold text-ink">{S.theme.heading}</h2>
            <p className="mb-3 mt-0.5 text-[13px] text-ink-3">{S.theme.hint}</p>
            <ThemePicker />
          </Card>
          <Card>
            <h2 className={heading}>{S.account.sessionsHeading}</h2>
            <SessionsSection />
          </Card>
        </div>
      </div>
      <Card>
        <h2 className={heading}>{S.account.dangerHeading}</h2>
        <DangerSection userId={userId} />
      </Card>
    </div>
  )
}
