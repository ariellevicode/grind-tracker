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
