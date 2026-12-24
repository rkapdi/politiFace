// Every user-facing string in one place, so voice can be audited and
// changed in one pass. Register: professional, direct, no em-dashes, no
// gamified language on the educator side.

export const S = {
  errors: {
    generic: 'Something went wrong on our side. Try again.',
    sessionExpired: 'Your session expired. Sign in again to continue.',
    offline: 'You appear to be offline. Check your connection and try again.',
    aggregateOnly:
      'This class reports aggregate data only, so per-student views are off.',
    notFaculty: 'Your account does not have faculty access to this class.',
    badSessionCode:
      'That code does not match a running session. Check it with your instructor.',
    displayName: 'Enter a display name between 2 and 40 characters.',
    membersOnly:
      'This session is limited to class members. Join the class in the app first.',
    questionClosed: 'That question just closed.',
    timeUp: 'Time is up for this question.',
    instructorsWatch:
      'Instructors watch their own sessions. To try it as a student, join with a student account.',
    noAccount:
      'No Politiface account uses that email. They need to sign in to the app or console once first.',
    needsInvite: 'That account has not redeemed a faculty invite code yet.',
    needsVerification:
      'Creating classes requires instructor access. Use your invite link, or request access from the home page.',
    classNameShort: 'Class names need at least 3 characters.',
    somethingBroke:
      'This view hit an unexpected error. Reload the page; your data is safe.',
    badHandle:
      "Display names use 3 to 30 letters, numbers, spaces, or . ' - _",
    handleTaken: 'That display name is taken.',
    deletionBlocked:
      'Your classes must be transferred or deleted before your account can be.',
    deletionIncomplete:
      'Something still references this account. Contact support to finish deletion.',
    badInvite:
      'That invite link has expired or was already used. Ask the person who invited you for a new one.',
    alreadyFaculty: 'You are already a verified instructor.',
    rosterName: 'Enter your name as your professor knows it (2 to 60 characters).',
    badClassCode:
      'That code does not match a class or a running session. Check it with your professor.',
    tooManyMessages:
      'This class has reached 5 messages this hour. Try again shortly.',
    dailyMessageLimit: 'This class has reached its 20 messages for today.',
    messageTooLong: 'Keep the message to 240 characters.',
    signInToJoin: 'Sign in with your email to join as a student.',
    personalEmailToJoin:
      'Please use a personal email, not your college one. Sign out, then sign in with a personal email to join.',
    youTeach: 'You teach this class. Run the session from your console instead.',
    courseIdentifier:
      "Use a neutral name like 'Rivera · Section A'. Course codes, section and CRN numbers aren't allowed.",
    classNotArchived: 'Archive the class before deleting it.',
    classNameMismatch: 'Type the class name exactly as shown to delete it.',
    classLiveOpen: 'This class has a live session running. End it before deleting the class.',
    classOwnQuestions:
      "This class has questions of its own, which are part of students' answer history, so it cannot be deleted. Keep it archived.",
    noSuchClass: 'That class no longer exists.',
    heldOutQuestions:
      'Some selected questions are reserved for an upcoming retention check. Remove them and start the session again.',
    sessionTitle: 'The session title must be 3 to 80 characters.',
    sessionQuestionCount: 'A session needs 1 to 50 questions.',
    sessionTimer: 'The timer must be 5 to 120 seconds.',
    sessionQuestionsGone:
      'Some of these questions are no longer available. Remove them and try again.',
    savedGone: 'That saved session is gone or was already started.',
    savedAlreadyStarted: 'That saved session was already started. Look under Past sessions.',
    savedMissing: 'That saved session no longer exists.',
  },
  empty: {
    classesTitle: 'No classes yet',
    classesHint:
      'Create your first class below. Students join it from the Politiface app with the class code.',
    studentsTitle: 'No students yet',
    studentsHint:
      'Share the class join code and students appear here as they enroll.',
    sessionsTitle: 'No live sessions yet',
    sessionsHint:
      'Run a session and students join from any browser with a code.',
    atRiskAllClear: 'No students yet.',
  },
  common: {
    exportCsv: 'Export CSV',
    exportStudentsCsv: 'Export students CSV',
    exportClassCsv: 'Export class CSV',
    signOut: 'Sign out',
    reload: 'Reload',
    cancel: 'Cancel',
    save: 'Save',
    loading: 'Loading',
    backToClass: 'Back to class',
    yourClasses: 'Your classes',
    console: 'Console',
    createClass: 'Create a class',
    checkingSession: 'Checking your session',
  },
  classNames: {
    hint: "Use a neutral name like 'Section A'. Course codes, section and CRN numbers, and the official course title aren't allowed.",
  },
  classCode: {
    label: 'Class code',
    hint: 'Students enter this code in the Politiface app to join your class. Students without the app join when they sign in to a live session.',
    copy: 'Copy code',
    copied: 'Copied',
  },
  students: {
    all: 'All',
    belowPass: 'Below pass',
    inactive: 'Inactive 7+ days',
    filterLabel: 'Filter students',
    find: 'Find a student',
    noMatch: 'No student matches that name.',
  },
  message: {
    open: 'Message class',
    title: 'Message the class',
    intro:
      'A short alert goes to every student with the app, and the message stays in their class inbox. Messages go to the whole class, so keep it general. Up to 5 an hour and 20 a day.',
    label: 'Message',
    send: 'Send to class',
    close: 'Close',
    sent: (devices: number) =>
      `Sent. ${devices} ${devices === 1 ? 'device' : 'devices'} alerted.`,
    noDevices:
      'Saved to the class inbox. No student devices are registered for alerts yet.',
    alertFailed:
      'Saved to the class inbox, but the phone alert did not go out. Students will see it next time they open the app.',
    recent: 'Sent to this class',
    none: 'No messages sent yet.',
  },
  policy: {
    perStudent: 'This class reports per-student detail to faculty.',
    pseudonymous: 'Students appear under stable pseudonyms, never names.',
    aggregateOnly: 'This class reports aggregate data only.',
  },
  pulse: {
    label: 'This week',
    passRate: 'Projected pass rate',
    passNote: (above: number, students: number) => `${above} of ${students} at or above the pass line`,
    passFloor: 'Appears once the class reaches 5 students.',
    seeWho: 'See who',
    reteach: 'Run a reteach session',
    message: 'Message the class',
  },
  assignment: {
    assigned:
      'Practice assigned and announced to the class. Retention checks run automatically at 7 and 21 days.',
  },
  onePager: {
    preparing: 'Preparing the class summary',
    blocked:
      'Your browser blocked the summary tab. Allow pop-ups for this site and try again.',
    noData:
      'No summary is available yet. It appears after the first nightly rollup for this class.',
    failed: 'The summary could not be loaded. Try again.',
  },
  ownQuestions: {
    heading: 'Your own questions',
    hint: 'Questions you write are visible only to this class and can be used in live sessions right away.',
    add: 'Add a question',
    edit: 'Edit',
    remove: 'Remove',
    confirmRemove: 'Remove this question?',
    removeHint:
      'It leaves the question picker. Past session results that used it are kept.',
    stem: 'Question',
    domain: 'FCLE domain',
    option: 'Option',
    correct: 'Correct answer',
    explanation: 'Explanation (optional)',
    citation: 'Source (optional)',
    create: 'Save question',
    update: 'Save changes',
    editNote:
      'Saving replaces the question with a new version. Select the correct answer again to confirm it.',
    emptyTitle: 'No questions of your own yet',
    emptyHint: 'Add one and it appears in the question picker marked as yours.',
    stemShort: 'Write a question of at least 10 characters.',
    optionsShort: 'Fill in at least two options.',
    pickCorrect: 'Select the correct answer.',
    correctBlank: 'The correct answer needs text.',
  },
  signIn: {
    title: 'Sign in to Politiface',
    intro: 'We email you a 6-digit code; there is no password.',
    email: 'Email',
    sendCode: 'Send code',
    sentTo: 'We emailed a 6-digit code to',
    code: 'Code',
    submit: 'Sign in',
    differentEmail: 'Use a different email',
    sendFailed: 'We could not send a code to that address. Check the email and try again.',
    badCode: 'That code did not match. Codes expire quickly; request a new one if needed.',
    rateLimited: 'Too many codes requested right now. Wait a minute and try again.',
    personalEmail:
      'Please use a personal email, not your college one. Teaching a class? Open your invite link first.',
  },
  welcome: {
    title: 'You are invited to Politiface as an instructor',
    invitedBy: 'Invited by',
    invalid:
      'This invite link has expired or was already used. Ask the person who invited you for a new one.',
    verifying: 'Setting up your instructor access',
    stepProfile: 'Your profile',
    stepClass: 'Your first class',
    profileHint: 'Your display name is shown to co-faculty and on class announcements.',
    classHint:
      "Use a neutral name like 'Section A'; course codes, section and CRN numbers, and the official course title aren't allowed. Students join with a code you get on the next screen.",
    next: 'Next',
    goHome: 'Go to your classes',
    createClass: 'Create class',
    className: 'Class name',
    classNamePlaceholder: 'Section A',
    term: 'Term, optional',
  },
  requestAccess: {
    title: 'Are you an instructor?',
    open: 'Set up instructor access',
    intro:
      'Request instructor access to create classes and run live sessions. If a colleague sent you an invite, enter the code here or open the link.',
    inviteCode: 'Invite code',
    useInvite: 'Use invite',
    requestHeading: 'No invite? Request access',
    school: 'School',
    courses: 'Courses you teach',
    coursesPlaceholder: 'American Government, 6 sections',
    note: 'Anything we should know (optional)',
    submit: 'Request access',
    pending: 'Request sent. You can create classes as soon as it is approved; this page updates on its own.',
    denied: 'Your request was not approved. Reply to your invite or contact support@politiface.app.',
  },
  student: {
    title: 'Your classes',
    none: 'You have not joined a class yet.',
    enterCode: 'Have a code from your professor?',
    enterCodeHint: 'It works for a class or a live session.',
    code: 'Class or session code',
    continue: 'Continue',
    sessionCode: 'Session code',
    joinClassButton: 'Join class',
    rosterName: 'Your name as your professor knows it',
    joined: 'You joined the class.',
    getAppPre: 'Practice between sessions with the',
    getAppLink: 'Politiface app',
    getAppPost: ', supplemental practice you choose.',
  },
  live: {
    start: 'Start live session',
    allowGuests: 'Allow guests without sign-in',
    joinedNoAnswers: 'Joined, no answers',
    filterDomain: 'Domain',
    allDomains: 'All domains',
    mineOnly: 'Only my questions',
    noMatches: 'No questions match these filters.',
    tooMany: 'A session can have up to 50 questions.',
    answered: (n: number, joined: number) => `${n} of ${joined} answered`,
    finish: 'Finish session',
    endConfirm: 'End this session for everyone?',
    endYes: 'End session',
    endNo: 'Keep running',
    standings: 'Final standings',
    print: 'Print',
    questions: 'Questions',
    questionResult: (index: number, result: string) =>
      `Question ${index}: ${result}`,
    correct: 'correct',
    incorrect: 'incorrect',
    unanswered: 'no answer',
    answeredOf: (n: number) => `${n} answered`,

    // Saved sessions: prepared in advance, started later.
    saveForLater: 'Save for later',
    saveChanges: 'Save changes',
    saving: 'Saving',
    plannedFor: 'Planned for (optional)',
    plannedHint: 'A label for your saved list. Nothing starts by itself.',
    editingSaved: 'Editing a saved session. Save your changes, then start it from the list.',
    savedNotice: 'Saved. Start it from Saved sessions when you are ready.',
    savedTitle: 'Saved sessions',
    savedIntro: 'Prepared in advance. Students cannot see one until you start it.',
    savedEmptyTitle: 'Nothing saved yet',
    savedEmptyHint: 'Set a session up and choose Save for later.',
    savedMeta: (questions: number, seconds: number) =>
      `${questions} ${questions === 1 ? 'question' : 'questions'}, ${seconds} seconds each`,
    guestsAllowed: 'guests allowed',
    planned: (when: string) => `Planned for ${when}`,
    noDate: 'No date set',
    savedBy: (handle: string) => `saved by ${handle}`,
    locked: (n: number) =>
      n === 1
        ? '1 question is reserved for a retention check. This session cannot start until the check ends or you swap the question.'
        : `${n} questions are reserved for a retention check. This session cannot start until the check ends or you swap them.`,
    startSaved: 'Start',
    starting: 'Starting',
    editSaved: 'Edit',
    editingBadge: 'editing',
    deleteSaved: 'Delete',
    deleteConfirm: (title: string) => `Delete the saved session "${title}"?`,
    deleteGroup: 'Confirm deleting the saved session',
    deleteYes: 'Delete',
    deleteNo: 'Keep',
    actionsFor: (title: string) => `Actions for ${title}`,
    goneQuestions: (n: number) =>
      n === 1
        ? '1 question in this session is no longer in the question bank.'
        : `${n} questions in this session are no longer in the question bank.`,
    removeGone: 'Remove from the session',
  },
  join: {
    title: 'Join a live session',
    with: 'with',
    signInIntro:
      'Sign in to join with a personal email, not your college one. If you use the Politiface app, use the same email so it is one account.',
    joinAs: 'Join as',
    firstTimeName: 'Your name as your professor knows it',
    joinClass: 'Join',
    notYou: 'Not you? Sign out',
    signedInAs: 'Signed in as',
    guest: 'Join without signing in',
    guestNote: 'Guest answers count for this session only and are not added to your class record.',
    guestName: 'Your name',
    continue: 'Continue',
    openConsole: 'Open your console',
    yourself: 'yourself',
    tryAgain: 'Try again',
    backHome: 'Back to your classes',
  },
  staffTools: {
    inviteOpen: 'Invite a colleague',
    inviteTitle: 'Invite an instructor',
    inviteHint: 'Creates a single-use link that verifies them and walks them into their first class. Links expire in 14 days.',
    recipient: 'Their email (optional, for your records)',
    note: 'Note (optional)',
    mint: 'Create invite link',
    inviteLinkLabel: 'Invite link',
    copy: 'Copy link',
    copied: 'Copied',
  },
  provenance: {
    verified: 'Server-verified',
  },
  theme: {
    heading: 'Appearance',
    hint: 'Applies to this browser only.',
    dark: 'Charcoal',
    darkHint: 'Dark. The default.',
    light: 'Studio',
    lightHint: 'Light. Best for projectors and print.',
    toLight: 'Switch to light theme',
    toDark: 'Switch to dark theme',
  },
  account: {
    title: 'Account',
    profileHeading: 'Profile',
    displayName: 'Display name',
    displayNameHint:
      "Shown to co-faculty and on announcements. 3 to 30 letters, numbers, spaces, or . ' - _",
    school: 'School',
    saved: 'Saved.',
    emailHeading: 'Sign-in email',
    changeEmail: 'Change email',
    newEmail: 'New email',
    personalEmail: 'Please use a personal email, not your college one.',
    emailPending:
      'Check both inboxes. Confirmation links went to the old and the new address; the change completes when both are confirmed.',
    sessionsHeading: 'Sessions',
    signOutEverywhere: 'Sign out of all devices',
    signOutEverywhereHint:
      'Use this if you signed in on a shared or lost device. Every device, this one included, then needs a fresh emailed code.',
    dangerHeading: 'Danger zone',
    deleteAccount: 'Delete account',
    deleteWarning:
      'This permanently deletes your account, profile, and activity history. It cannot be undone.',
    deleteConfirmPrompt: 'Type DELETE to confirm.',
    blockedIntro:
      'These classes still have members, so your account cannot be deleted yet. Transfer each class to a co-faculty, or remove it first.',
    transferOwnership: 'Transfer ownership',
    transferTo: 'New owner',
    noCoFaculty:
      'No co-faculty on this class yet. Add one in the class Settings tab, then transfer ownership here.',
  },
} as const
