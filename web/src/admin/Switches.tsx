import { useState } from 'react'
import { useSetSwitch, useSwitches, type SwitchKey } from './adminApi'
import { A } from './strings'

/** Pause live sessions or Duel for everyone. Turning one off asks first. */
export function Switches() {
  const switches = useSwitches()
  const set = useSetSwitch()
  const [confirming, setConfirming] = useState<SwitchKey | null>(null)
  const change = (key: SwitchKey, enabled: boolean) => {
    setConfirming(null)
    set.mutate({ key, enabled })
  }
  const error = switches.error ?? set.error
  return (
    <section className="rounded-xl bg-panel p-5" aria-label={A.switches.title}>
      <h2 className="text-[15px] font-bold text-ink">{A.switches.title}</h2>
      <p className="text-xs text-ink-3">{A.switches.sub}</p>
      {error ? <p className="sev-fail mt-2" role="alert">{error.message}</p> : null}
      <ul className="mt-3 flex flex-col gap-3">
        {(switches.data ?? []).map(s => (
          <li key={s.key} className="flex flex-col gap-2">
            <div className="flex items-center justify-between gap-3">
              <span className="font-semibold text-ink">{A.switches.names[s.key]}</span>
              <span className={s.enabled ? 'sev-ok' : 'sev-fail'}>
                {s.enabled ? A.switches.on : A.switches.off}
              </span>
            </div>
            {confirming === s.key ? (
              <div className="flex flex-col gap-2">
                <p className="text-ink-2">{A.switches.effect[s.key]}</p>
                <div className="flex gap-2">
                  <button type="button" onClick={() => change(s.key, false)}
                    className="rounded-full bg-control px-4 py-1.5 font-semibold text-risk">
                    {A.switches.confirmOff}
                  </button>
                  <button type="button" onClick={() => setConfirming(null)}
                    className="rounded-full bg-control px-4 py-1.5 font-semibold text-ink">
                    {A.switches.cancel}
                  </button>
                </div>
              </div>
            ) : (
              <button type="button" disabled={set.isPending}
                onClick={() => (s.enabled ? setConfirming(s.key) : change(s.key, true))}
                className="self-start rounded-full bg-control px-4 py-1.5 font-semibold text-ink">
                {s.enabled ? A.switches.turnOff(A.switches.names[s.key]) : A.switches.turnOn(A.switches.names[s.key])}
              </button>
            )}
          </li>
        ))}
      </ul>
    </section>
  )
}
