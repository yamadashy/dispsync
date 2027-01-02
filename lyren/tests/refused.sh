#!/bin/bash
# What the build proves: the same source with one thing wrong must be refused, by the check of
# never_falls.lyr (law) or by the build of a program.
# Usage: tests/refused.sh PATH_TO_LYR
set -eu
lyr=$(realpath "$1")
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap '/bin/rm -rf "$dir"' EXIT

# refuse NAME law|PROGRAM FILE CODE SED [MESSAGE]: the change to the FILE in app/ is for sed.
refuse() (
  at="$dir/$1"
  mkdir "$at" && cp -R .config.lyr app "$at"
  sed "$5" "app/$3" > "$at/app/$3"
  ! cmp -s "app/$3" "$at/app/$3" || { echo "FAIL $1 changes nothing"; exit 1; }
  cd "$at"
  case $2 in
    law) said=$("$lyr" check app/never_falls.lyr 2>&1) ;;
    *)   said=$("$lyr" build "//app:$2" --profile dev 2>&1) ;;
  esac && { echo "FAIL $1 was not refused"; exit 1; }
  # In a file of the program. N31 is called a warning, but nothing is built.
  [[ $said =~ (^|/|$'\n')app/[a-z0-9_]+\.lyr:[0-9]+:[0-9]+\ +(error|warning)\[$4\]\ ([^$'\n']*) && ${BASH_REMATCH[3]} = "${6-}"* ]] ||
    { echo "FAIL $1 was refused with something else: $said"; exit 1; }
)
changes=()
change() { refuse "$@" & changes+=($!); }
# The percentage is the right one, and from 0 to 100.
change over     nits percent.lyr  N31 's/when 300 \* whole ≤ sum -> (level, gain, base, whole, 100 \* whole)/when 300 * whole ≤ sum -> (level, gain, base, whole, sum - 200 * whole)/'
change under    nits percent.lyr  N31 's/when sum ≤ 200 \* whole ->/when sum ≤ 199 * whole ->/'
change top      nits percent.lyr  N30 's/(level, gain, base, whole, 100 \* whole)/(level, gain, base, whole, 99 * whole)/'
change other    nits percent.lyr  N31 's/(level, gain, base, whole, sum - 200 \* whole)/(0, gain, base, whole, sum - 200 * whole)/'
# The value is this share of the maximum, to the nearest, and not above it.
change rounds   nits percent.lyr  N31 's/u128 max \* u128 over2 + 50 \* u128 whole/u128 max * u128 over2 + 49 * u128 whole/'
change unscaled nits percent.lyr  N30 's/div (u128 max \* u128 over + 50 \* u128 whole)/div (100 * u128 over + 50 * u128 whole)/'
# Neither ever falls.
change falls    nits percent.lyr  N31 's/sum - 200 \* whole)$/300 * whole - sum)/'
change order    law  never_falls.lyr N30 's/(n ≤ n2) ∧/(n2 ≤ n) ∧/'
change base     law  never_falls.lyr N30 's/ ∧ (b = b2) ∧/ ∧/'
change loose    law  answer.lyr   N31 '/(over = 100 \* whole) ∨/d'
change swaps    law  never_falls.lyr N31 's/(p, q) -> in_order p q/(p, q) -> in_order q p/'
# Nothing overflows, and the readings are within the limits this needs.
change rise     nits percent.lyr  N31 's/u64 rise \* 8)/u64 rise * 9)/'
change headroom nits percent.lyr  N31 's/(0 < n) ∧ (n ≤ 2147483648)/n ≤ 2147483648/'
change level    nits readings.lyr N30 's/| ok n when n ≤ 4294967295 -> ok (u32 n)/| ok n -> ok (u32 n)/'
change reading  nits readings.lyr N31 's/| ok n when n ≤ 2147483648 -> ok n/| ok n -> ok n/'
# No value goes to a monitor that was not compared with its maximum, or with a made-up one.
change compared monitor ddc.lyr N30 's/when wanted ≤ max ->/when wanted ≤ 65535 ->/' "Nothing proves what the function asks for"
change made_up monitor monitor.lyr N30 's/order_for way (string.view a.said) n with/some (ddc.set_order 65535 n) with/' "ddc has no public name set_order"
change forged monitor monitor.lyr N30 's/order_for way (string.view a.said) n with/some (ddc.order (data := "840310ffff", most := "ffff")) with/' "This type keeps its representation private to its module"
# What only reads cannot change the monitor, and a dry run can neither do that nor write a file.
change looks    follow follow.lyr N30 's/^      keep_answer d reply;$/      (match ddc.order_after (string.view reply) 50 with | some o -> (let _ := bus.change_brightness (port_of d) o; ()) | none -> ()); keep_answer d reply;/' "Calling bus.change_brightness has the effect"
change would    monitor monitor.lyr N30 '/^let would_set /,/^$/s/^      success$/      let _ := bus.change_brightness "" p.order; success/' "Calling bus.change_brightness has the effect"
change direct   follow follow.lyr N30 's/bus.change_brightness (port_of d) order with/bus.carried (port_of d) order with/' "bus has no public name carried"
change dry_file follow follow.lyr N30 's/^  | (owed.write_old _ _ k) *-> k true$/  | (owed.write_old old lines k) -> (let _ := fs.write_text old lines; k true)/' "The body has an effect that its type does not name"
change no_dry   follow follow.lyr N30 's/with in_a_dry_run$/with owed.on_disk/' "Calling mac.really has the effect change_brightness"
# What only reads can start no command, so it cannot get around that, also not with the handler.
# The restore can start none either, but for the change.
change starts   follow follow.lyr N30 's/argument, exit,/argument, tool, exit,/; s/^      keep_answer d reply;$/      (let _ := process.output (tool "dispsync-ddc"); ()); keep_answer d reply;/' "Calling process.output has the effect process"
change shows    monitor monitor.lyr N30 '/^let show /,/^$/s/^      success$/      let _ := process.output (tool "dispsync-ddc"); success/; s/^let env.std.(encoding.hex, host.(/let env.std.(process, encoding.hex, host.(tool, /' "Calling process.output has the effect process"
change really   follow follow.lyr N30 's/^      keep_answer d reply;$/      (match ddc.order_after (string.view reply) 50 with | some o -> (with bus.really (let _ := bus.change_brightness (port_of d) o; ())) | none -> ()); keep_answer d reply;/' "Calling bus.really has the effect process"
change restores follow owed.lyr N30 '/^let set_to /,/^$/s/^    | err what -> err what$/    | err what -> (let _ := process.output (tool "pkill"); err what)/; s/^let env.std.(fs, host.(/let env.std.(process, fs, host.(tool, /' "Calling process.output has the effect process"
# After the first change there is no way out of follow that forgets the first brightness.
change forgets  follow follow.lyr N30 's/^    | policy.restore _ *-> over (put_back d first owed.tries)$/    | policy.restore _ -> over (failure 1)/' "Expected settled"
change made_end follow follow.lyr N30 's/^    | policy.restore _ *-> over (put_back d first owed.tries)$/    | policy.restore _ -> over owed.is_back/' "owed has no public name is_back"
change no_room  follow follow.lyr N30 's/match turned d s first what with$/match (ok (take_turn d s first what) : result turn oom) with/' "Calling take_turn can raise oom"
change unkept   follow follow.lyr N30 's/went (asked d (policy.problem_of s))$/went (sent (owed.first (old := "", name := "", value := 50)) d 0 0 0)/' "This type keeps its representation private to its module"
change rewrites follow follow.lyr N30 's/-> over (put_back d first owed.tries)$/-> (let _ := owed.write_old "" ""; over (put_back d first owed.tries))/' "Calling owed.write_old has the effect write_old"
change unnamed  follow policy.lyr N30 's/^  | gave_way$/  | gave_way\n  | another/' "Some values match nothing here, such as finish another"
# The tries to put the brightness back come to an end, and so does the way to them.
change endless  follow follow.lyr N30 's/^        put_back d first (left - 1)$/        put_back d first left/' "Nothing shows that the calls of put_back end"
change no_turn  follow follow.lyr N30 's/^      | nobody -> went (rested d ms)$/      | nobody -> (let what := rested d ms; take_turn d s first what)/' "Nothing shows that the calls of take_turn end"
# Nothing that follow says can end it before the brightness is back, as log does without a reader.
change ends_there follow follow.lyr N30 's/fail, state),$/fail, log, state),/; /^let sent /,/^$/s/^          say d "set /          log "set /' "Calling log has the effect"
# What is read back is compared with what was sent.
change other_value follow owed.lyr N30 's/a.found.current order$/a.found.current a.found.current order/' "Expected order, found u16"
# follow sends nothing that is already there, too large or too soon, and nothing to a monitor above its maximum.
change same     follow policy.lyr N31 's/when ¬(from = to) ∧ /when /'
change above    follow policy.lyr N31 's/when ¬(from = to) ∧ (from ≤ max) ∧/when ¬(from = to) ∧/'
change too_much follow policy.lyr N31 's/ ∧ (to ≤ max) ∧ (150 ≤ ago) -> ($/ ∧ (150 ≤ ago) -> (/'
change too_soon follow policy.lyr N31 's/(150 ≤ ago) -> ($/(100 ≤ ago) -> (/'
# follow cannot write into what the policy knows, such as when the last value was sent.
change hurries  follow follow.lyr N30 's/^let stepped :$/let hurry : mut policy.memory -> () \/ state :=\n  | m when 0 < vec.len m.items -> (m.items[0].sent_ago := 1000000;)\n  | _ -> ()\n\n&/' "This type keeps its representation private to its module"
# Without a light of the built-in display no value for the monitor can be calculated, and the policy has to say what then.
change unseen   follow policy.lyr N30 '/^let move /,/^$/{/^    | dark /d;}' "Some values match nothing here, such as dark"
change as_zero  follow policy.lyr N30 '/^let move /,/^$/s/^    | dark  *-> resting s$/    | dark  -> changing s s.value (wanted s.aim s.max s.value) s.max s.sent_ago/' "Expected light, found aim"
# What the owner asks for with the slider goes the same way as what sync sends.
change slid     follow policy.lyr N31 's/^    | by_hand (some to) -> changing s s.value to s.max s.sent_ago$/    | by_hand (some to) -> send (s.value, to, s.max, s.sent_ago)/'
# The engine of the app: what only reads cannot change a monitor, and nothing but i2c.lyr can make
# a connection, a reply or an order.
change watches  sync syncing.lyr N30 's/^      world.pause 50;$/      let _ := world.change (place, 50);/' "Calling world.change has the effect change"
# A line of the app is no way around the policy, and following does not move the built-in display.
change at_once  sync syncing.lyr N30 's/^            d.seats\[at\].wish := some (u16_within n r.max);$/            let _ := world.change (at, u16_within n r.max);/' "Calling world.change has the effect change"
change moves    sync syncing.lyr N30 's/^    s.wish := waiting s;$/    let _ := world.slide (world.share_of 50);/' "Calling world.slide has the effect slide"
# The slider of the built-in display ends at 100 %.
change too_far  sync syncing.lyr N31 's/ ∧ (n ≤ 10000) -> ($/ ∧ (n ≤ 20000) -> (/'
change any_far  sync syncing.lyr N30 's/world.slide (world.share_of n) with/world.slide (world.share (parts := n,)) with/' "This type keeps its representation private"
change ordered  sync i2c.lyr N30 's/match ddc.order_after (string.view c.reply) value with/match some (ddc.set_order 65535 value) with/' "ddc has no public name set_order"
change linked   sync sync.lyr N30 's/l.connection := i2c.open l.monitor.proxy;/l.connection := some (i2c.connection (handle := 1, reply := ""));/' "This type keeps its representation private to its module"
for pid in "${changes[@]}"; do wait "$pid" || bad=1; done
[ -z "${bad:-}" ] || exit 1
# Only these start the helper. No type says this for nits and for what is outside of the handlers.
[ "$(grep -l '"dispsync-ddc"' app/*.lyr | xargs)" = "app/bus.lyr app/mac.lyr" ] || { echo "FAIL another file starts dispsync-ddc"; exit 1; }
[ "$(grep -l 'IOAVService' app/*.lyr)" = app/i2c.lyr ] || { echo "FAIL another file names the functions for I2C"; exit 1; }
[ "$(grep -l 'DisplayServicesSet' app/*.lyr)" = app/slider.lyr ] || { echo "FAIL another file names the function for the slider"; exit 1; }
echo "${#changes[@]} changes refused"
