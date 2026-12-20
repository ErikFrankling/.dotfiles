# nix, as agents see it (shadows the real one on PATH). Everything runs here
# on the pc: small builds and evals are quick on this CPU. Evaluating a whole
# NixOS or Home Manager configuration takes 3-4 GB and about two minutes, so
# those wait for each other under one lock (several at once is what froze the
# pc on 2026-10-21). For a job that will take ~10+ minutes, use nix-remote or
# heavy instead. Outside the agent slice, and in Erik's T3 terminals, it is
# the real nix with no lock.
#
# samsung-ablo uses the same guard for every caller (@guardAll@ = 1, through
# ./eval-guard.nix): there a whole evaluation is ~5 GB of a ~17 GB laptop, and
# on 2026-12-20 one from an agent's `rebuild` (nh -> nix build) ran uncapped
# at the agents' oom_score_adj. It also runs capped (@capMemory@) and as
# earlyoom's first victim.
real=@realNix@
lock=${XDG_RUNTIME_DIR:-/tmp}/nixos-eval.lock
guard_all="@guardAll@"
cap_memory="@capMemory@"

if [ -z "$guard_all" ]; then
  case "$(cat /proc/self/cgroup 2>/dev/null)" in
    */t3code-terminal-*) exec "$real" "$@" ;;
    */app-t3code.slice/*) ;;
    *) exec "$real" "$@" ;;
  esac
fi

case " $* " in
  *nixosConfigurations* | *homeConfigurations*) ;;
  *) exec "$real" "$@" ;;
esac
case " $* " in
  *" --store "* | *" --store="*) exec "$real" "$@" ;;
esac

exec 9>"$lock"
if ! @flock@ -n 9; then
  echo "nix (eval guard): another system evaluation is running on this machine; waiting for it (one at a time)" >&2
  @flock@ 9
fi

# And only with room for it. On 2026-11-14 17:53 an evaluation reached 2.9 GB
# with 3.5 GB available while a Gradle daemon and a cargo build of other
# projects grew, and the kernel OOM killer fired machine-wide. Under the limit
# it waits (holding the lock, so the next one queues behind it); after 20
# minutes it gives up.
avail() {
  local k v _
  while read -r k v _; do
    if [ "$k" = MemAvailable: ]; then
      echo $((v / 1024))
      return
    fi
  done </proc/meminfo
}
need=${AGENT_NIX_MIN_AVAIL_MB:-@minAvailMB@} waited=0
while [ "$(avail)" -lt "$need" ]; do
  if [ "$waited" = 0 ]; then
    echo "nix (eval guard): only $(avail) MB of memory available, a system evaluation needs about 5 GB; waiting for $need MB (up to 20 minutes)" >&2
  fi
  if [ "$waited" -ge 1200 ]; then
    echo "nix (eval guard): @giveUpHint@" >&2
    exit 75
  fi
  sleep 10
  waited=$((waited + 10))
done

if [ -n "$cap_memory" ]; then
  # earlyoom's and the kernel's first victim, never an agent or Erik's apps.
  echo 1000 >/proc/self/oom_score_adj
  # In a capped scope of its own when there is a user manager to ask (not
  # under sudo or in a system unit); oom_score_adj carries over either way.
  if [ -S "${XDG_RUNTIME_DIR:-/nonexistent}/systemd/private" ]; then
    exec @systemdRun@ --user --scope --quiet --collect \
      -p MemoryMax="$cap_memory" -p MemorySwapMax=2G -- "$real" "$@"
  fi
fi
exec "$real" "$@"
