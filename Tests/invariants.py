"""Abstract, single-item model of Checklist and PinGroups. Requires z3-solver."""
from z3 import And, Bools, If, Implies, Ints, Not, Or, Solver, sat, unsat


def verify(name, claim, *assumptions, counterexample=False):
    solver = Solver()
    solver.add(*assumptions, Not(claim))
    result = solver.check()
    if result != (sat if counterexample else unsat):
        raise AssertionError((name, result, solver.sexpr()))
    if counterexample:
        print("COUNTEREXAMPLE", name, solver.model())
    else:
        print("PROVED", name)


done, ignored, later, scheduled, waiting, sent, manual, added = Bools(
    "done ignored later scheduled waiting sent manual added")
now, snooze, suggested, new_time, action = Ints("now snooze suggested new_time action")
opened = Not(Or(done, ignored))
locked = Or(manual, added, later)
editable = And(opened, Not(locked))
due = And(opened, If(later, snooze <= now, And(scheduled, suggested <= now)))
alert = And(due, Not(sent))
# Status values: 0 active, 1 waiting, 2 later, 3 completed, 4 ignored.
status = If(done, 3, If(ignored, 4, If(And(later, snooze > now), 2,
            If(due, 0, If(Or(waiting, scheduled), 1, 0)))))
verify("due promotes regardless of waiting flag", Implies(due, status == 0))
verify("future snooze suppresses earlier reminder",
       Implies(And(opened, later, snooze > now), And(status == 2, Not(alert))))
verify("closed items excluded from Pin and alerts",
       Implies(Not(opened), And(status >= 3, Not(alert))))
verify("Pin membership", Or(status == 0, status == 1) == And(opened, Not(And(later, snooze > now))))
verify("automatic resolution cannot change a locked item",
       Implies(locked, Or(done, editable) == done))

# 0..4 mark, 5 model resolves, 6 model rejects a rule suggestion, 7 unchanged.
new_done = If(action < 5, action == 3, Or(done, And(editable, action == 5)))
new_ignored = If(action < 5, action == 4, Or(ignored, And(editable, action == 6)))
verify("closure of disjoint terminal sets from empty base",
       Not(And(new_done, new_ignored)), Not(And(done, ignored)), action >= 0, action <= 7)
next_scheduled = Or(scheduled, And(alert, later))
next_later = And(later, Not(alert))
next_date = If(And(alert, later), snooze, suggested)
next_due = And(opened, If(next_later, snooze <= now, And(next_scheduled, next_date <= now)))
verify("collection preserves due state", next_due == due)
verify("second collection sends nothing", Not(And(next_due, Not(Or(sent, alert)))))
same = And(scheduled, Not(later), new_time == suggested, sent, due)
verify("old rebuild reset sent flag", Not(And(opened, new_time <= now)), same, counterexample=True)
verify("preserving sent flag prevents duplicate", Not(And(opened, new_time <= now,
       Not(And(new_time == suggested, sent)))), same)

active, count, limit = Ints("active count limit")
collapsed, = Bools("collapsed")
visible = active + If(collapsed, 0, count)
height = If(And(count == 0, active < 2), 56,
            55 + 38 * If(visible > 6, 6, visible) + If(And(active > 0, count > 0), 32, 0))
verify("Pin height bounds in points", And(height >= 55, height <= 315), active >= 0, count >= 0)
batch = If(count < 5, count, 5)
verify("review makes progress and respects cap", And(batch >= 1, batch <= 5, count - batch >= 0),
       count > 0)
head = (limit - 3) / 2
tail = limit - head - 3
verify("clipping budgets including separator", And(head >= 0, tail >= 0, head + tail + 3 == limit),
       limit > 3)

# Same chat, reply and kind. Compare the input tuples before hashing.
source1, source2, mr1, mr2, chat, reply, kind = Ints("source1 source2 mr1 mr2 chat reply kind")
distinct = Or(source1 != source2, mr1 != mr2)
old1 = [chat, reply, kind]
old2 = [chat, reply, kind]
def different(a, b):
    return Or(*[x != y for x, y in zip(a, b)])

verify("old MR identity drops request number", different(old1, old2),
       mr1 == 118, mr2 == 125, counterexample=True)
verify("source and number distinguish MR tuples",
       different([source1, *old1, mr1], [source2, *old2, mr2]), distinct)
verify("old unqualified review keys collide", different([chat, reply], [chat, reply]),
       source1 == 1, source2 == 2, counterexample=True)
verify("new review tuples separate clients", different([source1, chat, reply], [source2, chat, reply]),
       source1 != source2)
