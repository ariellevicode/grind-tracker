# Phase 1 assumptions

Where spec section 2 leaves room, the rule engine (`lib/src/ledger.dart`) does
the following. Items marked **[ask]** change results and are open questions.

1. **[ask] Debt is the whole shortfall.** A short day that the balance can't
   cover makes `debt = goal - worked`, even if part of it could have been
   covered. Example: balance +4 h, 0 h worked -> balance -2 h, debt 6 h (not 2 h).
2. **[ask] A day that owes debt and reaches only its own goal is "missed".**
   The spec defines productive as goal + debt. So 8 h on a day that needed
   6 h + 6 h: the earlier day is missed, this day is missed too (streak 0),
   no new debt, and the +2 h still go to the balance.
3. **[ask] "Ask me at rollover" with no answer.** The day shows as waiting
   and does not break the streak. The answer is taken until the next
   rollover; with no answer by then the day counts as covered.
4. **[ask] Debt skips a bought day.** Like a rest day, a bought day does not
   have to pay a debt; it is due on the next normal work day.
5. **[ask] Live balance.** The balance shown today = all ended days, minus
   days off already bought (cost taken when bought), plus work already done
   today if today is bought. Work on a normal day is added at rollover.
6. Covering checks the balance after the cost of any days off already bought.
7. A bought day is always shown as "bought", never productive, however much
   is worked; that work goes to the balance (`worked - cost`).
8. Cost of a day off = the goal in force for that day; buying needs a
   balance of at least that cost. Rest days can't be bought. A cancellation
   made after the day started is ignored.
9. Debt meter: minutes count toward the goal first and the debt after, since
   the day only counts once it reaches goal + debt in total.
10. Kept idle time ("Were you working?" -> keep) counts as work, marked.
11. Overlapping timer sessions (two devices) are merged, never counted twice.
12. A rollover hour change, like a goal or rest-day change, applies from the
    next day. Day D runs from D at its rollover to D+1 at D+1's rollover.
13. Today counts in the streak once it reaches its requirement (or is
    bought); before that it neither adds nor breaks.
14. Minutes per day are summed in seconds and rounded down.

# Phase 2 choices (laptop app)

15. Idle prompt: "Keep" adds the idle time (marked) and the timer carries on
    from when input came back; "Discard" drops it and the timer stays paused.
    With no answer the timer just stays paused.
16. Time per task ("2.5 / 3 h") counts timer time and manual entries.
17. Timer sessions can't be edited or deleted. Manual entries can be deleted.
18. The export can be pasted back into the import unchanged: the import
    accepts and ignores the export's extra fields (`doneAt`, `hoursSpent`,
    `exportedAt`, `summary`). Any other unknown field is still an error.
19. Import: a delete for an id that doesn't exist is shown and skipped; a
    milestone can only be deleted once it has no tasks.

## Phase 3 choices (sync, sign-in, phone app)

20. Sign-in is email and password. The spec allows email or Google; Google
    sign-in on a Windows app needs extra setup, so it is left out for now.
21. First sign-in: data already on the laptop moves up into an empty account.
    If the account already has data, the account wins and the old local file
    is kept next to it as `grind_data.json.before-sync-<time>`. Data that was
    synced with one account is never moved into another.
22. Moving the timer ends the other device's part at the moment you move it.
    Any device can pause or stop the timer; a paused timer belongs to
    whichever device resumes it.
23. If two devices start the timer at the same moment while both are offline,
    the one that syncs last wins, and the other's unfinished part is lost.
24. The "Were you working?" prompt stays on the laptop. Kept idle time is
    saved even if the phone stopped the timer in the meantime.
25. The phone's ongoing notification and the "Still working?" check after
    3 hours come in phase 4 with the other notifications. Until then the
    timer still keeps counting when the app is closed, because it is stored
    as a start time.
26. Finished days are also written to `days/{date}` as a cache, as in spec
    section 10. Nothing reads them back; the app always rebuilds from the raw
    data.


## Phase 4 choices (phone widget)

27. The widget is built without the `home_widget` package: a small channel in
    `MainActivity` and a native widget do the same job with no extra
    dependency.
28. "at risk" means the goal isn't reached yet and either it is 22:00 or
    later (the spec's danger time), or the work left no longer fits before
    the day ends. Otherwise it's "on track". On a rest day or a bought day
    the word is "rest day" or "day off", and the ring has no goal.
29. The 7 squares: productive is green, saved and covered are amber, missed
    is red, rest and bought days are blue. Today is an outline until the
    goal is reached; a day still waiting on debt or a cover choice is an
    amber outline.
30. The widget redraws every 30 minutes and whenever the app pushes. While
    the timer runs it adds the minutes itself, and after the day ends it
    moves to the next day's goal. Debt from the day that just ended shows
    once the app opens again.
31. Two widgets: small (2 x 2) and wide (4 x 2) with the 7 squares and the
    next task. Tapping either opens the app on the Today screen, where the
    timer is.

## Phase 4 choices (notifications, tray)

32. Notification times, quiet hours and the on/off switch are synced, so both
    devices follow the same settings. The debt reminder defaults to 08:00.
33. Each device plans today's and tomorrow's notifications from the data and
    plans again on every change, so a goal reached on the other device
    cancels them once this device has synced. Tomorrow's are a best guess
    until the app runs that day.
34. Progress checks are skipped once the goal would already be reached at
    that time. While the timer runs, the plan assumes it keeps running.
35. A streak milestone (7, 14, 30, 50, 100) is celebrated once, on the
    device running the timer, or on this one when no timer runs.
36. The phone shows an ongoing "Timer running" notification with a clock
    and a Pause button while its own timer runs, and asks "Still working?"
    after 3, 6, 9 and 12 hours without a break. The laptop keeps its idle
    check instead.
37. Tray: one click starts or pauses the timer, a double click opens the
    window, and the right-click menu has Open, Start/Pause and Quit. Closing
    the window keeps the app in the tray; Quit in the menu ends it. The
    icon is amber (with a dot while running), red when at risk, green when
    done and grey on rest days and days off.
38. "Start with Windows" is a per-laptop switch in Settings. It starts the
    app in the tray, without opening the window.
