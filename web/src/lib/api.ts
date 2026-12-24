// The typed data layer. Every metric the app shows comes from a spine RPC;
// nothing is computed client-side. Server raise texts are mapped to plain
// sentences here, once.
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { supabase } from './supabase'
import { logOpsEvent } from './opsLog'
import { PERSONAL_EMAIL_REFUSAL } from './personalEmail'
import { S } from './strings'
import type { Database, Json } from './database.types'

type Fns = Database['public']['Functions']

export type ClassOverviewRow = Fns['my_faculty_overview']['Returns'][number]
export type CohortOverview = Fns['cohort_overview']['Returns'][number]
export type DomainStatRow = Fns['cohort_domain_stats']['Returns'][number]
export type TopMissRow = Fns['cohort_top_misses']['Returns'][number]
export type TrendRow = Fns['cohort_engagement_trend']['Returns'][number]
export type AtRiskRow = Fns['at_risk_students']['Returns'][number]
export type ProgressRow = Fns['cohort_student_progress']['Returns'][number]
export type SessionRow = Fns['cohort_live_sessions']['Returns'][number]
export type SessionStatRow = Fns['live_session_stats']['Returns'][number]
export type SessionReportRow = Fns['live_session_report']['Returns'][number]

export type ReportingPolicy = {
  resolution: 'per_student' | 'pseudonymous' | 'aggregate_only'
  identity_display: 'roster' | 'display_name' | 'pseudonym'
  raw_retention_days: number | null
  effective: 'per_student' | 'pseudonymous' | 'aggregate_only'
}

export type Drilldown = {
  identity: { student_ref: string; display_name: string }
  domains: {
    domain_id: number
    name: string
    readiness: number | null
    accuracy: number | null
  }[]
  weak_objectives: {
    objective_id: string
    code: string
    title: string
    readiness: number
  }[]
  activity: {
    last_active: string | null
    answers_7d: number
    answers_28d: number
    answers_total: number
    accuracy: number
  }
  live_sessions: {
    session_id: string
    title: string
    held_at: string
    correct: number
    answered: number
  }[]
  mocks: { completed: number; best_score: number | null }
  suggestions: string[]
}

export type LiveJoin = {
  id: string
  title: string
  status: 'lobby' | 'question' | 'reveal' | 'ended'
  index: number
  total: number
  question_seconds: number
}

export type LiveQuestion = {
  status: 'lobby' | 'question' | 'reveal' | 'ended'
  index?: number
  total?: number
  question_seconds?: number
  started_at?: string | null
  question?: {
    id: string
    stem: string
    options: { key: string; text: string }[]
  }
}

export type LiveRevealData = {
  question_id: string
  correct_key: string
  explanation: string | null
  counts: Record<string, number>
}

export type ScoreboardRow = {
  rank: number
  handle: string
  score: number
  correct_count: number
  is_me: boolean
}

const FRIENDLY: Record<string, string> = {
  'this class reports aggregate data only': S.errors.aggregateOnly,
  'not faculty of this cohort': S.errors.notFaculty,
  'invalid or ended session code': S.errors.badSessionCode,
  'enter a display name (2 to 40 characters)': S.errors.displayName,
  'this session is limited to class members': S.errors.membersOnly,
  'question is not open': S.errors.questionClosed,
  'time is up': S.errors.timeUp,
  'instructors watch their own sessions': S.errors.instructorsWatch,
  'no Politiface account uses that email': S.errors.noAccount,
  'that account has not redeemed a faculty invite code yet':
    S.errors.needsInvite,
  'instructor verification required': S.errors.needsVerification,
  'class name too short': S.errors.classNameShort,
  'Handle must be 3 to 20 letters, numbers, or underscores.':
    S.errors.badHandle,
  "Display names use 3 to 30 letters, numbers, spaces, or . ' - _":
    S.errors.badHandle,
  'That handle is taken.': S.errors.handleTaken,
  deletion_incomplete: S.errors.deletionIncomplete,
  'invalid or exhausted invite code': S.errors.badInvite,
  'already a verified instructor': S.errors.alreadyFaculty,
  'enter your name as your professor knows it (2 to 60 characters)':
    S.errors.rosterName,
  'invalid join code': S.errors.badClassCode,
  'sign in with your email to join as a student': S.errors.signInToJoin,
  [PERSONAL_EMAIL_REFUSAL]: S.errors.personalEmailToJoin,
  'you teach this class': S.errors.youTeach,
  'join the class first': S.errors.membersOnly,
  'too many messages this hour (5 max); try again shortly':
    S.errors.tooManyMessages,
  'daily message limit reached for this class': S.errors.dailyMessageLimit,
  'message is too long (240 characters max)': S.errors.messageTooLong,
  // Archiving and deleting classes (admin console).
  'archive the class before deleting it': S.errors.classNotArchived,
  'type the class name exactly to delete it': S.errors.classNameMismatch,
  "end the class's live session before deleting it": S.errors.classLiveOpen,
  'this class has questions of its own and cannot be deleted': S.errors.classOwnQuestions,
  'no such class': S.errors.noSuchClass,
  // Saved live sessions (see lib/liveDrafts.ts).
  'the title must be 3 to 80 characters': S.errors.sessionTitle,
  'the title cannot contain a course number': S.errors.courseIdentifier,
  'a session needs 1 to 50 questions': S.errors.sessionQuestionCount,
  'the timer must be 5 to 120 seconds': S.errors.sessionTimer,
  'question list contains unknown, unpublished, repeated, or foreign-cohort questions':
    S.errors.sessionQuestionsGone,
  'no such saved session, or it was already started': S.errors.savedGone,
  'this saved session was already started': S.errors.savedAlreadyStarted,
  'no such saved session': S.errors.savedMissing,
}

export function friendlyMessage(error: { message: string }): string {
  const exact = FRIENDLY[error.message]
  if (exact) return exact
  const msg = error.message.toLowerCase()
  if (msg.startsWith('blocked_by_cohorts')) {
    return S.errors.deletionBlocked
  }
  if (msg.includes('_no_course_id')) {
    return S.errors.courseIdentifier
  }
  if (msg.includes('reserved for a scheduled retention check')) {
    return S.errors.heldOutQuestions
  }
  if (msg.includes('jwt') || msg.includes('expired')) {
    return S.errors.sessionExpired
  }
  if (
    msg.includes('failed to fetch') ||
    msg.includes('networkerror') ||
    msg.includes('load failed')
  ) {
    return S.errors.offline
  }
  return S.errors.generic
}

type FnName = keyof Fns & string

async function rpc<T>(fn: FnName, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(
    fn as never,
    args as never,
  )
  if (error) throw new Error(friendlyMessage(error))
  return data as T
}

// ── plain fetchers (also used outside hooks: guest flow, live loops) ────────
export const myClasses = () =>
  rpc<ClassOverviewRow[]>('my_faculty_overview')
export const myCohortRole = (cohortId: string) =>
  rpc<'student' | 'faculty' | 'ta' | null>('my_cohort_role', { p_cohort: cohortId })
export const reportingPolicy = (cohortId: string) =>
  rpc<ReportingPolicy>('get_reporting_policy', { p_cohort: cohortId })
export const cohortOverview = (cohortId: string) =>
  rpc<CohortOverview[]>('cohort_overview', { p_cohort: cohortId }).then(r => r[0])
export const domainStats = (cohortId: string) =>
  rpc<DomainStatRow[]>('cohort_domain_stats', { p_cohort: cohortId })
export const topMisses = (cohortId: string) =>
  rpc<TopMissRow[]>('cohort_top_misses', { p_cohort: cohortId })
export const engagementTrend = (cohortId: string, days: number) =>
  rpc<TrendRow[]>('cohort_engagement_trend', { p_cohort: cohortId, p_days: days })
export const atRiskStudents = (cohortId: string, threshold: number) =>
  rpc<AtRiskRow[]>('at_risk_students', { p_cohort: cohortId, p_threshold: threshold })
export const studentProgress = (cohortId: string) =>
  rpc<ProgressRow[]>('cohort_student_progress', { p_cohort: cohortId })
export const studentDrilldown = (cohortId: string, studentRef: string) =>
  rpc<Drilldown>('student_drilldown', {
    p_cohort: cohortId,
    p_student_ref: studentRef,
  })
export const cohortSessions = (cohortId: string) =>
  rpc<SessionRow[]>('cohort_live_sessions', { p_cohort: cohortId })
export const sessionStats = (sessionId: string) =>
  rpc<SessionStatRow[]>('live_session_stats', { p_session: sessionId })
export const sessionReport = (sessionId: string) =>
  rpc<SessionReportRow[]>('live_session_report', { p_session: sessionId })
export const getLiveQuestion = (sessionId: string) =>
  rpc<LiveQuestion>('get_live_question', { p_session: sessionId })
export const submitLiveAnswer = (
  sessionId: string,
  questionId: string,
  key: string,
) =>
  rpc<{ accepted: boolean }>('submit_live_answer', {
    p_session: sessionId,
    p_question: questionId,
    p_key: key,
  })
export const liveReveal = (sessionId: string) =>
  rpc<LiveRevealData>('live_reveal', { p_session: sessionId })
export const liveScoreboard = (sessionId: string) =>
  rpc<ScoreboardRow[]>('live_scoreboard', { p_session: sessionId })
export const joinLiveSessionGuest = (code: string, displayName: string) =>
  rpc<LiveJoin>('join_live_session_guest', {
    p_code: code,
    p_display_name: displayName,
  })
// First sign-in bootstrapping: the console needs a profiles row (RLS lets
// a user insert only their own). Handle is auto-generated; users can
// change it in the app later.
export const ensureProfile = async (userId: string): Promise<void> => {
  const existing = await supabase
    .from('profiles')
    .select('id')
    .eq('id', userId)
    .maybeSingle()
  if (existing.error || existing.data) return
  await supabase.from('profiles').insert({
    id: userId,
    handle: `user_${userId.replace(/-/g, '').slice(0, 8)}`,
  })
}

export const createCohort = (name: string, term: string | null) =>
  rpc<{ id: string; join_code: string }>('create_cohort', {
    p_name: name,
    p_term: term,
  })

export const signInAnonymously = async () => {
  const { data, error } = await supabase.auth.signInAnonymously()
  if (error) throw new Error(friendlyMessage(error))
  return data
}

export type ConsoleRole = 'staff' | 'faculty' | 'ta' | 'student' | 'none'
export const myConsoleRole = () => rpc<ConsoleRole>('my_console_role')

// Whether this account is one of the two founders, who get the admin
// console. Stale for up to 5 minutes, which is fine: admin status never
// changes mid-session in practice.
export const useAmAdmin = () =>
  useQuery({
    queryKey: ['am-admin'],
    queryFn: () => rpc<boolean>('am_admin'),
    staleTime: 5 * 60_000,
  })

// Whether this faculty account has completed instructor verification
// (redeemed an invite or been approved). Unverified co-faculty and TAs
// also get console role 'faculty'/'ta', so this gates faculty-only actions
// like minting invites that would otherwise fail with an unmapped error.
export const amVerifiedFaculty = () => rpc<boolean>('am_verified_faculty')
export const useAmVerifiedFaculty = (enabled = true) =>
  useQuery({
    queryKey: ['am-verified-faculty'],
    queryFn: amVerifiedFaculty,
    enabled,
  })

export type InvitePreview = { valid: boolean; inviter: string | null }
export const invitePreview = (code: string) =>
  rpc<InvitePreview>('invite_preview', { p_code: code })
export const redeemFacultyInvite = async (code: string): Promise<void> => {
  await rpc('redeem_faculty_invite', { p_code: code })
}
export const inviteLink = (code: string) =>
  `${window.location.origin}${window.location.pathname}#/welcome?invite=${code}`

export type AccessRequest = {
  id: string
  status: 'pending' | 'approved' | 'denied'
  school: string
  courses: string
  note: string | null
  created_at: string
}
export type PendingRequest = {
  id: string
  user_id: string
  handle: string
  email: string
  school: string
  courses: string
  note: string | null
  created_at: string
}
export type StudentClass = {
  cohort_id: string
  name: string
  term: string | null
  professor: string | null
  roster_name: string | null
}
export type SessionPreview = {
  title: string
  status: LiveJoin['status']
  allow_guests: boolean
  class_name: string
  professor: string | null
  is_member: boolean
  role: 'student' | 'faculty' | 'ta' | null
  roster_name: string | null
}
export const liveSessionPreview = (code: string) =>
  rpc<SessionPreview>('live_session_preview', { p_code: code })
export const joinLiveSession = (code: string) =>
  rpc<LiveJoin>('join_live_session', { p_code: code })
export const joinLiveSessionAsStudent = (code: string, rosterName: string | null) =>
  rpc<LiveJoin>('join_live_session_as_student', {
    p_code: code,
    ...(rosterName ? { p_roster_name: rosterName } : {}),
  })

export type PulseCardData = {
  kind: 'at_risk' | 'weak_domain' | 'participation'
  headline: string
  detail: string
}

export type CohortPulse = {
  below_floor?: boolean
  students: number
  active_7d?: number
  above_line?: number
  at_risk?: number
  model_version?: string
  sentence: string
  cards: PulseCardData[]
}

export type CohortDistribution = {
  below_floor?: boolean
  students: number
  bins?: Record<string, number>
  avg?: number
  above_line?: number
  pass_line: number
  model_version?: string
}

export const cohortPulse = (cohortId: string) =>
  rpc<CohortPulse>('cohort_pulse', { p_cohort: cohortId })
export const cohortDistribution = (cohortId: string) =>
  rpc<CohortDistribution>('cohort_distribution', { p_cohort: cohortId })

export type StudentTrend = {
  pass_line: number
  model_version?: string
  weeks: {
    week_start: string
    projected: number | null
    answers: number
    accuracy: number | null
  }[]
}

export const studentTrend = (cohortId: string, studentRef: string) =>
  rpc<StudentTrend>('student_trend', {
    p_cohort: cohortId,
    p_student_ref: studentRef,
  })
export const useStudentTrend = (cohortId: string, studentRef: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'student', studentRef, 'trend'],
    queryFn: () => studentTrend(cohortId, studentRef),
  })

export const useAssignPractice = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (a: { cohortId: string; domainId: number }) => {
      const res = await rpc<{ input_id: string; domain: string }>(
        'assign_domain_practice',
        { p_cohort: a.cohortId, p_domain: a.domainId },
      )
      await pushLatestAnnouncement(a.cohortId)
      return res
    },
    onSuccess: (_d, a) => {
      void qc.invalidateQueries({ queryKey: ['cohort', a.cohortId] })
    },
  })
}

export type TaRow = { user_id: string; display: string }

// TAs on a cohort: membership rows are member-readable under RLS; handles
// come from profiles (co-cohort members may read them).
export const cohortTas = async (cohortId: string): Promise<TaRow[]> => {
  const members = await supabase
    .from('cohort_members')
    .select('user_id, roster_name')
    .eq('cohort_id', cohortId)
    .eq('role', 'ta')
  if (members.error) throw new Error(friendlyMessage(members.error))
  const rows = members.data ?? []
  if (rows.length === 0) return []
  const profiles = await supabase
    .from('profiles')
    .select('id, handle')
    .in('id', rows.map(r => r.user_id))
  if (profiles.error) throw new Error(friendlyMessage(profiles.error))
  const handles = new Map((profiles.data ?? []).map(p => [p.id, p.handle]))
  return rows.map(r => ({
    user_id: r.user_id,
    display: r.roster_name ?? handles.get(r.user_id) ?? r.user_id,
  }))
}

// Co-faculty on a cohort (excluding the caller), for ownership transfer.
export const cohortCoFaculty = async (
  cohortId: string,
  selfId: string,
): Promise<TaRow[]> => {
  const members = await supabase
    .from('cohort_members')
    .select('user_id, roster_name')
    .eq('cohort_id', cohortId)
    .eq('role', 'faculty')
    .neq('user_id', selfId)
  if (members.error) throw new Error(friendlyMessage(members.error))
  const rows = members.data ?? []
  if (rows.length === 0) return []
  const profiles = await supabase
    .from('profiles')
    .select('id, handle')
    .in('id', rows.map(r => r.user_id))
  if (profiles.error) throw new Error(friendlyMessage(profiles.error))
  const handles = new Map((profiles.data ?? []).map(p => [p.id, p.handle]))
  return rows.map(r => ({
    user_id: r.user_id,
    display: r.roster_name ?? handles.get(r.user_id) ?? r.user_id,
  }))
}

export type MyProfile = { handle: string; school: string | null }

export const myProfile = async (userId: string): Promise<MyProfile> => {
  const { data, error } = await supabase
    .from('profiles')
    .select('handle, school')
    .eq('id', userId)
    .single()
  if (error) throw new Error(friendlyMessage(error))
  return data
}

export type DeletionBlocker = { cohort_id: string; name: string; others: number }

export type PickableQuestion = {
  id: string
  stem: string
  domain_id: number
  cohort_id: string | null
}

// Published questions a session may draw from: the system bank plus this
// cohort's own faculty-authored items (RLS enforces the same rule server-side).
export const pickableQuestions = async (
  cohortId: string,
): Promise<PickableQuestion[]> => {
  const { data, error } = await supabase
    .from('questions')
    .select('id, stem, domain_id, cohort_id')
    .eq('review_status', 'published')
    .or(`cohort_id.is.null,cohort_id.eq.${cohortId}`)
    .order('domain_id')
  if (error) throw new Error(friendlyMessage(error))
  return data ?? []
}

export type QuestionOption = { key: string; text: string }

export type OwnQuestion = {
  id: string
  stem: string
  domain_id: number
  options: QuestionOption[]
}

// This cohort's faculty-authored questions that are currently in use.
// Answer keys are server-only, so they never come back here.
export const ownQuestions = async (cohortId: string): Promise<OwnQuestion[]> => {
  const { data, error } = await supabase
    .from('questions')
    .select('id, stem, domain_id, options')
    .eq('cohort_id', cohortId)
    .eq('author', 'faculty')
    .eq('review_status', 'published')
    .order('created_at', { ascending: false })
  if (error) throw new Error(friendlyMessage(error))
  return (data ?? []).map(q => ({
    ...q,
    options: (q.options ?? []) as QuestionOption[],
  }))
}

export type DomainRow = { id: number; code: string; name: string }

export const domains = async (): Promise<DomainRow[]> => {
  const { data, error } = await supabase
    .from('domains')
    .select('id, code, name')
    .order('ordinal')
  if (error) throw new Error(friendlyMessage(error))
  return data ?? []
}

export type CohortInfo = { name: string; term: string | null; join_code: string }

// Name and join code for a class page header. Members can read their own
// class row under RLS, so no RPC is needed.
export const cohortInfo = async (cohortId: string): Promise<CohortInfo> => {
  const { data, error } = await supabase
    .from('cohorts')
    .select('name, term, join_code')
    .eq('id', cohortId)
    .single()
  if (error) throw new Error(friendlyMessage(error))
  return data
}

export type LiveSessionMeta = {
  id: string
  title: string
  status: string
  join_code: string
  question_seconds: number
}

export const liveSessionMeta = async (
  sessionId: string,
): Promise<LiveSessionMeta> => {
  const { data, error } = await supabase
    .from('live_sessions')
    .select('id, title, status, join_code, question_seconds')
    .eq('id', sessionId)
    .single()
  if (error) throw new Error(friendlyMessage(error))
  return data
}

export const participantCount = async (sessionId: string): Promise<number> => {
  const { count, error } = await supabase
    .from('live_participants')
    .select('*', { count: 'exact', head: true })
    .eq('session_id', sessionId)
  if (error) throw new Error(friendlyMessage(error))
  return count ?? 0
}

// ── query hooks ─────────────────────────────────────────────────────────────
export const useMyConsoleRole = (enabled = true) =>
  useQuery({ queryKey: ['console-role'], queryFn: myConsoleRole, enabled })
export const useMyAccessRequest = () =>
  useQuery({
    queryKey: ['access-request'],
    queryFn: () => rpc<AccessRequest | null>('my_faculty_access_request'),
    refetchInterval: q =>
      q.state.data?.status === 'pending' ? 15_000 : false,
  })
export const useFacultyRequests = (enabled: boolean) =>
  useQuery({
    queryKey: ['admin', 'faculty-requests'],
    queryFn: () => rpc<PendingRequest[]>('admin_list_faculty_requests'),
    enabled,
  })
export const useMyStudentClasses = () =>
  useQuery({
    queryKey: ['student-classes'],
    queryFn: () => rpc<StudentClass[]>('my_student_classes'),
  })
export const useCohortPulse = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'pulse'],
    queryFn: () => cohortPulse(cohortId),
  })
export const useCohortDistribution = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'distribution'],
    queryFn: () => cohortDistribution(cohortId),
  })
export const usePickableQuestions = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'pickable'],
    queryFn: () => pickableQuestions(cohortId),
  })
export const useOwnQuestions = (cohortId: string, enabled = true) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'own-questions'],
    queryFn: () => ownQuestions(cohortId),
    enabled,
  })
export const useDomains = () =>
  useQuery({ queryKey: ['domains'], queryFn: domains, staleTime: Infinity })
export const useLiveSessionMeta = (sessionId: string) =>
  useQuery({
    queryKey: ['session', sessionId, 'meta'],
    queryFn: () => liveSessionMeta(sessionId),
  })
export const useParticipantCount = (sessionId: string, enabled: boolean) =>
  useQuery({
    queryKey: ['session', sessionId, 'participants'],
    queryFn: () => participantCount(sessionId),
    enabled,
    refetchInterval: 3000,
  })
export const useCohortTas = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'tas'],
    queryFn: () => cohortTas(cohortId),
  })
export const useMyClasses = () =>
  useQuery({ queryKey: ['classes'], queryFn: myClasses })
export const useCohortInfo = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'info'],
    queryFn: () => cohortInfo(cohortId),
  })
export const useCohortRole = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'role'],
    queryFn: () => myCohortRole(cohortId),
  })
export const useReportingPolicy = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'policy'],
    queryFn: () => reportingPolicy(cohortId),
  })
export const useCohortOverview = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'overview'],
    queryFn: () => cohortOverview(cohortId),
  })
export const useDomainStats = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'domains'],
    queryFn: () => domainStats(cohortId),
  })
export const useTopMisses = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'misses'],
    queryFn: () => topMisses(cohortId),
  })
export const useEngagementTrend = (cohortId: string, days = 28) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'trend', days],
    queryFn: () => engagementTrend(cohortId, days),
  })
export const useAtRisk = (cohortId: string, threshold = 0.6) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'at-risk', threshold],
    queryFn: () => atRiskStudents(cohortId, threshold),
  })
export const useStudentProgress = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'progress'],
    queryFn: () => studentProgress(cohortId),
  })
export const useDrilldown = (cohortId: string, studentRef: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'student', studentRef],
    queryFn: () => studentDrilldown(cohortId, studentRef),
  })
export const useCohortSessions = (cohortId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'sessions'],
    queryFn: () => cohortSessions(cohortId),
  })
export const useSessionStats = (sessionId: string, enabled = true) =>
  useQuery({
    queryKey: ['session', sessionId, 'stats'],
    queryFn: () => sessionStats(sessionId),
    enabled,
  })
export const useSessionReport = (sessionId: string, enabled = true) =>
  useQuery({
    queryKey: ['session', sessionId, 'report'],
    queryFn: () => sessionReport(sessionId),
    enabled,
    retry: false,
  })

// ── account ─────────────────────────────────────────────────────────────────
export const useMyProfile = (userId: string) =>
  useQuery({
    queryKey: ['me', 'profile', userId],
    queryFn: () => myProfile(userId),
    enabled: userId !== '',
  })

export const useUpdateMyProfile = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { handle?: string; school?: string }) =>
      rpc<Json>('update_my_profile', {
        ...(a.handle !== undefined ? { p_handle: a.handle } : {}),
        ...(a.school !== undefined ? { p_school: a.school } : {}),
      }),
    onSuccess: () => {
      void qc.invalidateQueries({ queryKey: ['me'] })
    },
  })
}

export const useDeletionBlockers = () =>
  useQuery({
    queryKey: ['me', 'deletion-blockers'],
    queryFn: () => rpc<DeletionBlocker[]>('account_deletion_blockers'),
  })

export const useCohortCoFaculty = (cohortId: string, selfId: string) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'co-faculty', selfId],
    queryFn: () => cohortCoFaculty(cohortId, selfId),
    enabled: selfId !== '',
  })

export const useTransferOwnership = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { cohortId: string; newOwner: string }) =>
      rpc('transfer_cohort_ownership', {
        p_cohort: a.cohortId,
        p_new_owner: a.newOwner,
      }),
    onSuccess: () => {
      void qc.invalidateQueries({ queryKey: ['me'] })
      void qc.invalidateQueries({ queryKey: ['classes'] })
    },
  })
}

export const useDeleteAccount = () =>
  useMutation({ mutationFn: () => rpc<undefined>('delete_my_account') })

// ── mutations ───────────────────────────────────────────────────────────────
export const useRequestFacultyAccess = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { school: string; courses: string; note: string }) =>
      rpc<AccessRequest>('request_faculty_access', {
        p_school: a.school,
        p_courses: a.courses,
        ...(a.note ? { p_note: a.note } : {}),
      }),
    onSuccess: () => void qc.invalidateQueries({ queryKey: ['access-request'] }),
  })
}

export const useDecideFacultyRequest = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { id: string; approve: boolean }) =>
      rpc('admin_decide_faculty_request', { p_id: a.id, p_approve: a.approve }),
    // Also refreshes the console home's pending-requests count.
    onSuccess: () => void qc.invalidateQueries({ queryKey: ['admin'] }),
  })
}

export const useMintFacultyInvite = () =>
  useMutation({
    mutationFn: (a: { note?: string; recipientEmail?: string }) =>
      rpc<string>('mint_faculty_invite', {
        ...(a.note ? { p_note: a.note } : {}),
        ...(a.recipientEmail ? { p_recipient_email: a.recipientEmail } : {}),
      }),
  })

export const useJoinClass = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { code: string; rosterName: string }) =>
      rpc<string>('join_cohort', {
        p_code: a.code,
        p_roster_name: a.rosterName,
      }),
    onSuccess: () => {
      void qc.invalidateQueries({ queryKey: ['student-classes'] })
      void qc.invalidateQueries({ queryKey: ['console-role'] })
    },
  })
}

function useCohortMutation<A>(fn: (args: A) => Promise<unknown>, cohortKeyOf: (args: A) => string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: fn,
    onSuccess: (_data, args) => {
      void qc.invalidateQueries({ queryKey: ['cohort', cohortKeyOf(args)] })
    },
  })
}

export const useCreateCohort = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { name: string; term: string | null }) =>
      createCohort(a.name, a.term),
    onSuccess: () => void qc.invalidateQueries({ queryKey: ['classes'] }),
  })
}

export const useSetReportingPolicy = () =>
  useCohortMutation(
    (a: {
      cohortId: string
      resolution: ReportingPolicy['resolution']
      identityDisplay: ReportingPolicy['identity_display']
      retentionDays?: number | null
    }) =>
      rpc('set_reporting_policy', {
        p_cohort: a.cohortId,
        p_resolution: a.resolution,
        p_identity_display: a.identityDisplay,
        p_retention_days: a.retentionDays ?? null,
      }),
    a => a.cohortId,
  )

export const useLogExport = () => {
  return useMutation({
    mutationFn: (a: {
      cohortId: string
      kind:
        | 'csv_progress'
        | 'csv_at_risk'
        | 'csv_drilldown'
        | 'one_pager'
        | 'session_report'
    }) => rpc('log_report_export', { p_cohort: a.cohortId, p_kind: a.kind }),
  })
}

export const useAddTa = () =>
  useCohortMutation(
    (a: { cohortId: string; email: string }) =>
      rpc('add_cohort_ta', { p_cohort: a.cohortId, p_email: a.email }),
    a => a.cohortId,
  )

export const useRemoveTa = () =>
  useCohortMutation(
    (a: { cohortId: string; userId: string }) =>
      rpc('remove_cohort_ta', { p_cohort: a.cohortId, p_user: a.userId }),
    a => a.cohortId,
  )

export const useAddCoFaculty = () =>
  useCohortMutation(
    (a: { cohortId: string; email: string }) =>
      rpc('add_co_faculty', { p_cohort: a.cohortId, p_email: a.email }),
    a => a.cohortId,
  )

// The announcement row is the record students read in the in-app inbox; this
// call is what sends the phone alert. Delivery is best-effort, so a failure
// never undoes the send, but it is logged and reported: returns the number of
// devices alerted, or null if the alert did not go out.
export const pushAnnouncement = async (
  announcementId: string,
): Promise<number | null> => {
  try {
    const { data, error } = await supabase.functions.invoke<{ sent: number }>(
      'class-announce',
      { body: { announcement_id: announcementId } },
    )
    if (error) throw error
    return data?.sent ?? 0
  } catch (err) {
    logOpsEvent('client_error', {
      code: 'announce_push_failed',
      detail: { message: String((err as Error)?.message ?? err).slice(0, 200) },
    })
    return null
  }
}

// assign_domain_practice records its announcement but does not return the
// id, so find the row it just wrote: the caller's newest in this class.
const pushLatestAnnouncement = async (cohortId: string): Promise<void> => {
  const { data: auth } = await supabase.auth.getSession()
  const author = auth.session?.user.id
  if (!author) return
  const { data } = await supabase
    .from('class_announcements')
    .select('id')
    .eq('cohort_id', cohortId)
    .eq('author', author)
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle()
  if (data) await pushAnnouncement(data.id)
}

export const useSendAnnouncement = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: async (a: { cohortId: string; body: string }) => {
      const row = await rpc<{ id: string }>('send_class_announcement', {
        p_cohort: a.cohortId,
        p_body: a.body,
      })
      return { alerted: await pushAnnouncement(row.id) }
    },
    onSuccess: (_d, a) => {
      void qc.invalidateQueries({
        queryKey: ['cohort', a.cohortId, 'announcements'],
      })
    },
  })
}

export type Announcement = { id: string; body: string; created_at: string }

export const classAnnouncements = async (
  cohortId: string,
): Promise<Announcement[]> => {
  const { data, error } = await supabase
    .from('class_announcements')
    .select('id, body, created_at')
    .eq('cohort_id', cohortId)
    .order('created_at', { ascending: false })
    .limit(20)
  if (error) throw new Error(friendlyMessage(error))
  return data ?? []
}

export const useClassAnnouncements = (cohortId: string, enabled: boolean) =>
  useQuery({
    queryKey: ['cohort', cohortId, 'announcements'],
    queryFn: () => classAnnouncements(cohortId),
    enabled,
  })

// Faculty only under RLS: TAs would always read zero.
export const answeredCount = async (
  sessionId: string,
  questionId: string,
): Promise<number> => {
  const { count, error } = await supabase
    .from('live_answers')
    .select('*', { count: 'exact', head: true })
    .eq('session_id', sessionId)
    .eq('question_id', questionId)
  if (error) throw new Error(friendlyMessage(error))
  return count ?? 0
}

export const useAnsweredCount = (
  sessionId: string,
  questionId: string | undefined,
  enabled: boolean,
) =>
  useQuery({
    queryKey: ['session', sessionId, 'answered', questionId],
    queryFn: () => answeredCount(sessionId, questionId as string),
    enabled: enabled && questionId !== undefined,
    refetchInterval: 3000,
  })

export type OwnQuestionInput = {
  cohortId: string
  domainId: number
  stem: string
  options: QuestionOption[]
  answerKey: string
  explanation?: string
  citation?: string
  // Set when editing: the old version is retired once the new one exists.
  // Questions are never edited in place, so past session results keep the
  // wording students actually saw.
  replaces?: string
}

export const useSaveOwnQuestion = () =>
  useCohortMutation(async (a: OwnQuestionInput) => {
    const id = await rpc<string>('create_cohort_question', {
      p_cohort: a.cohortId,
      p_domain: a.domainId,
      p_stem: a.stem,
      p_options: a.options as unknown as Json,
      p_answer_key: a.answerKey,
      p_explanation: a.explanation || undefined,
      p_citation: a.citation || undefined,
    })
    if (a.replaces) {
      await rpc('retire_cohort_question', { p_question: a.replaces })
    }
    return id
  }, a => a.cohortId)

export const useRetireOwnQuestion = () =>
  useCohortMutation(
    (a: { cohortId: string; questionId: string }) =>
      rpc('retire_cohort_question', { p_question: a.questionId }),
    a => a.cohortId,
  )

export const useCreateLiveSession = () =>
  useCohortMutation(
    (a: {
      cohortId: string
      title: string
      questionIds: string[]
      questionSeconds: number
      allowGuests: boolean
    }) =>
      rpc<{ id: string; join_code: string; question_count: number }>(
        'create_live_session',
        {
          p_cohort: a.cohortId,
          p_title: a.title,
          p_question_ids: a.questionIds as unknown as Json,
          p_question_seconds: a.questionSeconds,
          p_allow_guests: a.allowGuests,
        },
      ),
    a => a.cohortId,
  )

export const useAdvanceLiveSession = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { sessionId: string }) =>
      rpc<{ status: string; index?: number; total?: number }>(
        'advance_live_session',
        { p_session: a.sessionId },
      ),
    onSuccess: (_d, a) => {
      void qc.invalidateQueries({ queryKey: ['session', a.sessionId] })
    },
  })
}

export const useEndLiveSession = () => {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (a: { sessionId: string }) =>
      rpc('end_live_session', { p_session: a.sessionId }),
    onSuccess: (_d, a) => {
      void qc.invalidateQueries({ queryKey: ['session', a.sessionId] })
    },
  })
}
