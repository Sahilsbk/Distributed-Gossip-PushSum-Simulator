# Architecture and protocol behavior

Each vertex is represented by an independent Erlang process. Its neighbor list is configured by the coordinating process. Gossip actors store the rumor reception count; Push-Sum actors store mass, weight, previous ratio and stability count.

The full graph stores O(N²) neighbor entries, while line and grid graphs store O(N). Imperfect-grid shortcut construction scans candidates per node, requiring O(N²) construction time in this implementation, even though the resulting adjacency lists use O(N) space. Actual 2D node counts are rounded to the next perfect square.

## Implementation variants

- `gossip_baseline.erl`: original baseline protocol; zero-failure experiments are the primary use. Its legacy per-message loss option can lose Push-Sum mass.
- `gossip_simulator.erl`: extended node and directed-link failure model. In Push-Sum, a simulated dropped send does not remove mass from the sender; the actor retries. A successful simulated transfer leaves half of the mass at the sender, but loss due to actor termination or messages in flight is not recovered.

Both variants retain the original topology and actor behavior. The repository revision adds explicit coordinator deadline checks before processing more mailbox messages, filters unstable ratios from timeout summaries, reports elapsed time for all statuses, and returns a nonzero exit code for malformed CLI arguments. The topology builder is exported for direct structural testing.

## Convergence

Gossip completion means every node has been informed or classified as failed; it does not require every actor to hear the rumor ten times. Nodes that reach the ten-message forwarding threshold can become passive before all nodes are reached.

Push-Sum convergence is based on the latest local stability messages received by the coordinator. Actors may still have messages in flight or report changed ratios; the snapshot is not a synchronized global state. An isolated node reports its retained ratio as locally stable, so disconnected networks can report local stability without agreement. Maximum error is evaluated against the original initial network average (N+1)/2, even in node-failure runs. This is a diagnostic relative to the original target, not an estimate of the surviving-node average.

## Failure model

Extended-mode node failures occur at startup. A failed seed actor can prevent initial propagation, causing timeout. Link failures are directed, triggered by attempted sends on available links, and may permanently disable a path or disable it temporarily. Node failure probability and link failure probabilities therefore have different meanings. No recovery of initial mass from failed nodes is attempted.

Randomized simulations are not deterministic across runs. Timeouts may arise from slow convergence, disconnected paths, or the stopping criterion; they do not independently identify the cause. The coordinator deadline starts near the seed message and excludes topology construction. Runtime scheduling and shutdown overhead are not strictly bounded.
