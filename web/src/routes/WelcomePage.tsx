import { useEffect, useState, type FormEvent } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useSession } from '../auth/SessionProvider'
import { EmailCodeForm } from '../auth/EmailCodeForm'
import {
  invitePreview,
  myClasses,
  myConsoleRole,
  redeemFacultyInvite,
  useCreateCohort,
  useMyProfile,
  useUpdateMyProfile,
} from '../lib/api'
import { PublicPage } from '../components/Brand'
import { S } from '../lib/strings'
import { Alert, Button, Card, Spinner } from '../components/ui'

const field = 'mt-1 w-full rounded-md border border-field-line bg-field text-ink px-3 py-2 text-sm'

function inviteFromHash(): string {
  const m = window.location.hash.match(/[?&]invite=([A-Za-z0-9]+)/)
  return m ? m[1].toUpperCase() : ''
}

// Generated handles ("user_1a2b...") are placeholders, not names.
const isGenerated = (h: string | undefined) => !h || /^user_[0-9a-f]{8,12}$/.test(h)

function Setup({ userId }: { userId: string }) {
  const profile = useMyProfile(userId)
  const update = useUpdateMyProfile()
  const create = useCreateCohort()
  const [step, setStep] = useState<'profile' | 'class'>('profile')
  const [handle, setHandle] = useState('')
  const [school, setSchool] = useState('')
  const [name, setName] = useState('')
  const [term, setTerm] = useState('')
  const [seeded, setSeeded] = useState(false)

  useEffect(() => {
    if (seeded || !profile.data) return
    setSeeded(true)
    if (!isGenerated(profile.data.handle)) setHandle(profile.data.handle)
    setSchool(profile.data.school ?? '')
    // Nothing to ask: go straight to the class.
    if (!isGenerated(profile.data.handle) && profile.data.school) setStep('class')
  }, [seeded, profile.data])

  const saveProfile = (e: FormEvent) => {
    e.preventDefault()
    update.mutate(
      { handle: handle.trim(), school: school.trim() },
      { onSuccess: () => setStep('class') },
    )
  }
  const createClass = (e: FormEvent) => {
    e.preventDefault()
    create.mutate(
      { name: name.trim(), term: term.trim() || null },
      {
        onSuccess: d => {
          window.location.hash = `#/class/${(d as { id: string }).id}`
        },
      },
    )
  }

  return step === 'profile' ? (
    <Card>
      <h2 className="text-base font-semibold text-ink">{S.welcome.stepProfile}</h2>
      <p className="mt-1 text-sm text-ink-3">{S.welcome.profileHint}</p>
      <form onSubmit={saveProfile} className="mt-3 flex flex-col gap-3">
        <label className="text-sm text-ink-2">
          {S.account.displayName}
          <input required minLength={3} maxLength={30} value={handle}
            onChange={e => setHandle(e.target.value)} className={field} />
        </label>
        <label className="text-sm text-ink-2">
          {S.account.school}
          <input maxLength={120} value={school}
            onChange={e => setSchool(e.target.value)} className={field} />
        </label>
        {update.error ? <Alert tone="error">{update.error.message}</Alert> : null}
        <div><Button type="submit" disabled={update.isPending}>{S.welcome.next}</Button></div>
      </form>
    </Card>
  ) : (
    <Card>
      <h2 className="text-base font-semibold text-ink">{S.welcome.stepClass}</h2>
      <p className="mt-1 text-sm text-ink-3">{S.welcome.classHint}</p>
      <form onSubmit={createClass} className="mt-3 flex flex-col gap-3">
        <label className="text-sm text-ink-2">
          {S.welcome.className}
          <input required minLength={3} value={name} placeholder={S.welcome.classNamePlaceholder}
            onChange={e => setName(e.target.value)} className={field} />
        </label>
        <label className="text-sm text-ink-2">
          {S.welcome.term}
          <input value={term} placeholder="2026F"
            onChange={e => setTerm(e.target.value)} className={field} />
        </label>
        {create.error ? <Alert tone="error">{create.error.message}</Alert> : null}
        <div><Button type="submit" disabled={create.isPending}>{S.welcome.createClass}</Button></div>
      </form>
    </Card>
  )
}

function Verify({ code, userId }: { code: string; userId: string }) {
  // Instructors who already have access skip the redeem (it would burn the code).
  const verified = useQuery({
    queryKey: ['welcome', 'verify', code, userId],
    queryFn: async () => {
      const role = await myConsoleRole()
      if (role !== 'staff' && role !== 'faculty') await redeemFacultyInvite(code)
      return { hasClasses: (await myClasses()).length > 0 }
    },
    retry: false,
    staleTime: Infinity,
  })
  // Decided once, on arrival: an instructor reopening an old invite link is
  // already set up. Creating a first class below must not re-trigger this.
  const alreadySetUp = verified.data?.hasClasses === true

  useEffect(() => {
    if (alreadySetUp) window.location.hash = '#/'
  }, [alreadySetUp])

  if (verified.error) {
    return (
      <>
        <Alert tone="error">{verified.error.message}</Alert>
        <a href="#/" className="text-sm font-medium text-ink underline">
          {S.welcome.goHome}
        </a>
      </>
    )
  }
  if (verified.isPending || alreadySetUp) {
    return <Spinner label={S.welcome.verifying} />
  }
  return <Setup userId={userId} />
}

export function WelcomePage() {
  const { session, loading } = useSession()
  const [code] = useState(inviteFromHash)
  const preview = useQuery({
    queryKey: ['invite-preview', code],
    queryFn: () => invitePreview(code),
    enabled: code !== '' && !loading,
    retry: false,
  })
  // While the session is still resolving, session is always null: do not
  // let that masquerade as signed-out (a returning signed-in instructor
  // would otherwise briefly see the email-code form).
  const signedIn = !loading && session !== null && !session.user.is_anonymous

  useEffect(() => {
    document.title = 'Politiface: instructor invite'
  }, [])

  if (loading) {
    return (
      <PublicPage>
        <h1 className="px-1.5 text-[28px] font-bold leading-tight tracking-[-0.03em] text-ink">{S.welcome.title}</h1>
        <Spinner label={S.common.checkingSession} />
      </PublicPage>
    )
  }

  // Signed in, the redeem itself is the check: a professor who already
  // redeemed this code (so it previews as used) is verified and skips it.
  return (
    <PublicPage>
      <h1 className="px-1.5 text-[28px] font-bold leading-tight tracking-[-0.03em] text-ink">{S.welcome.title}</h1>
      {code === '' ? (
        <Alert tone="error">{S.welcome.invalid}</Alert>
      ) : signedIn ? (
        <Verify code={code} userId={session.user.id} />
      ) : preview.isPending ? (
        <Spinner />
      ) : preview.error ? (
        <Alert tone="error">{preview.error.message}</Alert>
      ) : !preview.data.valid ? (
        <Alert tone="error">{S.welcome.invalid}</Alert>
      ) : (
        <>
          {preview.data?.inviter ? (
            <p className="text-sm text-ink-2">
              {S.welcome.invitedBy} <b>{preview.data.inviter}</b>
            </p>
          ) : null}
          <Card>
            <EmailCodeForm inviteCode={code} />
          </Card>
        </>
      )}
    </PublicPage>
  )
}
