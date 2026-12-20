
-module(gossip_baseline).
-export([main/1, build_topology/2]).

-define(DEFAULT_TIMEOUT_MS, 60000).
-define(GOSSIP_LIMIT, 10).
-define(PUSH_SUM_EPS, 1.0e-10).
-define(PUSH_SUM_STABLE_CHECKS, 3).

main(Args) ->
    case parse_args(Args) of
        {ok, N, Topology, Algorithm, FailureP, TimeoutMs, LinkP} ->
            run(N, Topology, Algorithm, FailureP, TimeoutMs, LinkP);
        {error, Reason} ->
            io:format(standard_error,
                "Usage: gossip --baseline numNodes (full|2D|line|imp2D) "
                "(gossip|push-sum) [node_failure_probability [timeout_seconds [link_failure_probability]]]~n"
                "Error: ~s~n", [Reason]),
            halt(2)
    end.

parse_args([N, T, A]) ->
    parse_args([N, T, A, "0", "60", "0"]);
parse_args([N, T, A, P]) ->
    parse_args([N, T, A, P, "60", "0"]);
parse_args([N, T, A, P, Timeout]) ->
    parse_args([N, T, A, P, Timeout, "0"]);
parse_args([N0, T0, A0, P0, Timeout0, LinkP0]) ->
    try
        N = to_integer(N0),
        true = N >= 1,
        Topology = parse_topology(normalize_string(T0)),
        Algorithm = parse_algorithm(normalize_string(A0)),
        P = to_probability(P0),
        true = P >= 0.0 andalso P =< 1.0,
        LinkP = to_probability(LinkP0),
        true = LinkP >= 0.0 andalso LinkP =< 1.0,
        TimeoutSeconds = to_integer(Timeout0),
        true = TimeoutSeconds >= 1,
        {ok, N, Topology, Algorithm, P, TimeoutSeconds * 1000, LinkP}
    catch
        error:{badmatch, false} ->
            {error, "node count/timeout must be positive and failure probability must be between 0 and 1"};
        _:_ ->
            {error, "invalid arguments; check all arguments"}
    end;
parse_args(_) ->
    {error, "expected 3 to 6 arguments"}.

to_integer(I) when is_integer(I) -> I;
to_integer(A) when is_atom(A) ->
    list_to_integer(atom_to_list(A));
to_integer(B) when is_binary(B) ->
    list_to_integer(binary_to_list(B));
to_integer(S) when is_list(S) ->
    list_to_integer(S).

normalize_string(S) when is_list(S) ->
    string:lowercase(S);
normalize_string(A) when is_atom(A) ->
    string:lowercase(atom_to_list(A));
normalize_string(B) when is_binary(B) ->
    string:lowercase(binary_to_list(B)).

to_probability(I) when is_integer(I) -> float(I);
to_probability(F) when is_float(F) -> F;
to_probability(A) when is_atom(A) ->
    to_probability(atom_to_list(A));
to_probability(B) when is_binary(B) ->
    to_probability(binary_to_list(B));
to_probability(S) when is_list(S) ->
    try list_to_float(S)
    catch _:_ -> float(list_to_integer(S))
    end.

parse_topology("full") -> full;
parse_topology("2d") -> grid2d;
parse_topology("line") -> line;
parse_topology("imp2d") -> imp2d;
parse_topology(_) -> throw(bad_topology).

parse_algorithm("gossip") -> gossip;
parse_algorithm("push-sum") -> push_sum;
parse_algorithm("push_sum") -> push_sum;
parse_algorithm(_) -> throw(bad_algorithm).

run(RequestedN, Topology, Algorithm, FailureP, TimeoutMs, LinkP) ->
    {ActualN, NeighborMap} = build_topology(RequestedN, Topology),
    Parent = self(),
    Ids = lists:seq(1, ActualN),

    Pids = maps:from_list([
        {Id, spawn(fun() ->
            actor_bootstrap(Algorithm, Id, Parent, FailureP)
        end)}
        || Id <- Ids
    ]),

    maps:foreach(
        fun(Id, Pid) ->
            Neighbors = [
                maps:get(NId, Pids)
                || NId <- maps:get(Id, NeighborMap)
            ],
            Pid ! {configure, Neighbors, LinkP}
        end,
        Pids
    ),

    StartId = rand:uniform(ActualN),
    StartTime = erlang:monotonic_time(microsecond),

    StartMessage = case Algorithm of
        gossip -> start_gossip;
        push_sum -> start_push_sum
    end,

    maps:get(StartId, Pids) ! StartMessage,

    {Status0, DoneMap, FailedMap} = case Algorithm of
        gossip ->
            wait_for_gossip_convergence(
                ActualN, #{}, #{}, TimeoutMs
            );
        push_sum ->
            wait_for_push_sum_convergence(
                ActualN, #{}, #{}, Pids, TimeoutMs
            )
    end,

    Duration = erlang:monotonic_time(microsecond) - StartTime,

    maps:foreach(
        fun(_Id, Pid) ->
            try exit(Pid, kill)
            catch _:_ -> ok
            end
        end,
        Pids
    ),

    Status = case {Status0, map_size(FailedMap)} of
        {converged, 0} -> converged;
        {converged, _} -> completed_with_failures;
        {Other, _} -> Other
    end,

    io:format("Nodes requested: ~B~n", [RequestedN]),
    io:format("Nodes actual: ~B~n", [ActualN]),
    io:format("Topology: ~s~n", [topology_name(Topology)]),
    io:format("Algorithm: ~s~n", [algorithm_name(Algorithm)]),
    io:format("Node failure probability: ~.4f~n", [FailureP]),
    io:format("Link failure probability: ~.4f~n", [LinkP]),
    io:format("Status: ~s~n", [atom_to_list(Status)]),

    case Algorithm of
        gossip ->
            io:format("Actors informed: ~B~n", [map_size(DoneMap)]);
        push_sum ->
            io:format(
                "Actors locally stable: ~B~n",
                [map_size(DoneMap)]
            )
    end,

    io:format("Failed actors: ~B~n", [map_size(FailedMap)]),
    io:format("Elapsed time: ~B microseconds~n", [Duration]),

    case Algorithm of
        push_sum ->
            print_push_sum_summary(DoneMap, ActualN);
        gossip ->
            ok
    end,
    ok.

print_push_sum_summary(DoneMap, ActualN) ->
    Target = (ActualN + 1) / 2,
    Ratios = [
        R || {_Id, R} <- maps:to_list(DoneMap), is_number(R)
    ],

    io:format("Expected average: ~.12f~n", [Target]),

    case Ratios of
        [] ->
            io:format("Maximum ratio error: unavailable~n", []);
        _ ->
            MaxError = lists:max([
                abs(R - Target) || R <- Ratios
            ]),
            io:format(
                "Maximum ratio error among completed actors: ~.12g~n",
                [MaxError]
            )
    end.

topology_name(full) -> "full";
topology_name(grid2d) -> "2D";
topology_name(line) -> "line";
topology_name(imp2d) -> "imp2D".

algorithm_name(gossip) -> "gossip";
algorithm_name(push_sum) -> "push-sum".

wait_for_gossip_convergence(N, Informed, Failed, TimeoutMs) ->
    Deadline = erlang:monotonic_time(millisecond) + TimeoutMs,
    wait_for_gossip_until(N, Informed, Failed, Deadline).

wait_for_gossip_until(N, Informed, Failed, Deadline) ->
    case erlang:monotonic_time(millisecond) >= Deadline of
        true -> {timeout, Informed, Failed};
        false -> wait_for_gossip_until_active(N, Informed, Failed, Deadline)
    end.

wait_for_gossip_until_active(N, Informed, Failed, Deadline) ->
    case map_size(Informed) + map_size(Failed) >= N of
        true ->
            {converged, Informed, Failed};
        false ->
            Remaining = max(
                0, Deadline - erlang:monotonic_time(millisecond)
            ),
            receive
                {informed, Id} ->
                    case maps:is_key(Id, Informed) orelse
                         maps:is_key(Id, Failed) of
                        true ->
                            wait_for_gossip_until(
                                N, Informed, Failed, Deadline
                            );
                        false ->
                            wait_for_gossip_until(
                                N, maps:put(Id, true, Informed),
                                Failed, Deadline
                            )
                    end;
                {done, _Id, _Value} ->
                    wait_for_gossip_until(
                        N, Informed, Failed, Deadline
                    );
                {failed, Id} ->
                    case maps:is_key(Id, Informed) orelse
                         maps:is_key(Id, Failed) of
                        true ->
                            wait_for_gossip_until(
                                N, Informed, Failed, Deadline
                            );
                        false ->
                            wait_for_gossip_until(
                                N, Informed,
                                maps:put(Id, true, Failed), Deadline
                            )
                    end
            after Remaining ->
                {timeout, Informed, Failed}
            end
    end.

wait_for_push_sum_convergence(N, Statuses, Failed, Pids, TimeoutMs) ->
    Deadline = erlang:monotonic_time(millisecond) + TimeoutMs,
    wait_for_push_sum_until(N, Statuses, Failed, Pids, Deadline).

wait_for_push_sum_until(N, Statuses, Failed, Pids, Deadline) ->
    case erlang:monotonic_time(millisecond) >= Deadline of
        true -> {timeout, extract_ratios(Statuses), Failed};
        false -> wait_for_push_sum_until_active(N, Statuses, Failed, Pids, Deadline)
    end.

wait_for_push_sum_until_active(N, Statuses, Failed, Pids, Deadline) ->
    EnoughActors = map_size(Statuses) + map_size(Failed) >= N,
    AllStable = maps:fold(
        fun(_Id, {_Ratio, Stable}, Acc) ->
            Acc andalso Stable
        end,
        true,
        Statuses
    ),

    case EnoughActors andalso AllStable of
        true ->
            {converged, extract_ratios(Statuses), Failed};
        false ->
            Remaining = max(
                0, Deadline - erlang:monotonic_time(millisecond)
            ),
            receive
                {push_sum_status, Id, Ratio, Stable} ->
                    case maps:is_key(Id, Failed) of
                        true ->
                            wait_for_push_sum_until(
                                N, Statuses, Failed, Pids, Deadline
                            );
                        false ->
                            NewStatuses = maps:put(
                                Id, {Ratio, Stable}, Statuses
                            ),
                            wait_for_push_sum_until(
                                N, NewStatuses, Failed, Pids, Deadline
                            )
                    end;
                {failed, Id} ->
                    NewStatuses = maps:remove(Id, Statuses),
                    NewFailed = maps:put(Id, true, Failed),
                    wait_for_push_sum_until(
                        N, NewStatuses, NewFailed, Pids, Deadline
                    )
            after Remaining ->
                {timeout, extract_ratios(Statuses), Failed}
            end
    end.

extract_ratios(Statuses) ->
    maps:map(
        fun(_Id, {Ratio, _Stable}) -> Ratio end,
        maps:filter(fun(_Id, {_Ratio, Stable}) -> Stable end, Statuses)
    ).

build_topology(N, full) ->
    Ids = lists:seq(1, N),
    {N, maps:from_list([
        {I, lists:delete(I, Ids)} || I <- Ids
    ])};

build_topology(N, line) ->
    Ids = lists:seq(1, N),
    {N, maps:from_list([
        {I, [J || J <- [I - 1, I + 1], J >= 1, J =< N]}
        || I <- Ids
    ])};

build_topology(N, Topology)
  when Topology =:= grid2d; Topology =:= imp2d ->
    L = ceil_sqrt(N),
    ActualN = L * L,
    Ids = lists:seq(1, ActualN),

    Base = maps:from_list([
        {I, grid_neighbors(I, L, ActualN)}
        || I <- Ids
    ]),

    case Topology of
        grid2d ->
            {ActualN, Base};
        imp2d ->
            WithExtra = maps:from_list([
                begin
                    Existing = maps:get(I, Base),
                    Candidates = [
                        J || J <- Ids,
                        J =/= I,
                        not lists:member(J, Existing)
                    ],
                    Extra = case Candidates of
                        [] -> [];
                        _ ->
                            [lists:nth(
                                rand:uniform(length(Candidates)),
                                Candidates
                            )]
                    end,
                    {I, Existing ++ Extra}
                end
                || I <- Ids
            ]),
            {ActualN, WithExtra}
    end.

ceil_sqrt(N) ->
    ceil_sqrt(N, 1).

ceil_sqrt(N, L) when L * L >= N ->
    L;
ceil_sqrt(N, L) ->
    ceil_sqrt(N, L + 1).

grid_neighbors(Id, L, N) ->
    Zero = Id - 1,
    Row = Zero div L,
    Col = Zero rem L,

    Candidates = [
        case Row > 0 of true -> Id - L; false -> none end,
        case Row < L - 1 of true -> Id + L; false -> none end,
        case Col > 0 of true -> Id - 1; false -> none end,
        case Col < L - 1 of true -> Id + 1; false -> none end
    ],

    [
        J || J <- Candidates,
        is_integer(J), J >= 1, J =< N
    ].

actor_bootstrap(Algorithm, Id, Parent, FailureP) ->
    receive
        {configure, Neighbors, LinkP} ->
            seed_random(),
            put(link_failure_probability, LinkP),
            case should_fail(FailureP) of
                true ->
                    report_failure(Id, Parent);
                false ->
                    case Algorithm of
                        gossip ->
                            gossip_wait(Id, Neighbors, Parent);
                        push_sum ->
                            push_sum_wait(Id, Neighbors, Parent)
                    end
            end
    end.

seed_random() ->
    A = erlang:phash2(self()),
    B = erlang:unique_integer([positive]),
    C = erlang:phash2(erlang:monotonic_time()),
    rand:seed(exsplus, {A + 1, B + 1, C + 1}).

should_fail(P) when P =< 0.0 ->
    false;
should_fail(P) when P >= 1.0 ->
    true;
should_fail(P) ->
    rand:uniform() =< P.

random_neighbor([]) ->
    none;
random_neighbor(Neighbors) ->
    lists:nth(rand:uniform(length(Neighbors)), Neighbors).

live_neighbors(Neighbors) ->
    [Pid || Pid <- Neighbors, is_process_alive(Pid)].

report_failure(Id, Parent) ->
    Parent ! {failed, Id}.

send_with_link_failure(Target, Message) ->
    P = case get(link_failure_probability) of
        undefined -> 0.0;
        Value -> Value
    end,
    case P >= 1.0 orelse (P > 0.0 andalso rand:uniform() =< P) of
        true -> ok;
        false -> Target ! Message
    end.

gossip_wait(Id, Neighbors, Parent) ->
    receive
        start_gossip ->
            Parent ! {informed, Id},
            gossip_loop(Id, Neighbors, Parent, 1);
        {rumor, _Rumor} ->
            Parent ! {informed, Id},
            gossip_loop(Id, Neighbors, Parent, 1)
    end.

gossip_loop(Id, _Neighbors, Parent, Count)
  when Count >= ?GOSSIP_LIMIT ->
    Parent ! {done, Id, undefined},
    gossip_passive();

gossip_loop(Id, Neighbors, Parent, Count) ->
    case random_neighbor(live_neighbors(Neighbors)) of
        none ->
            Parent ! {done, Id, undefined},
            gossip_passive();
        Target ->
            send_with_link_failure(Target, {rumor, network_rumor}),
            receive
                {rumor, _Rumor} ->
                    gossip_loop(
                        Id, Neighbors, Parent, Count + 1
                    )
            after 1 ->
                gossip_loop(Id, Neighbors, Parent, Count)
            end
    end.

gossip_passive() ->
    receive
        _AnyMessage ->
            gossip_passive()
    end.

push_sum_wait(Id, Neighbors, Parent) ->
    receive
        start_push_sum ->
            push_sum_loop(
                Id, Neighbors, Parent,
                float(Id), 1.0, undefined, 0
            );
        {push_sum, InS, InW} ->
            push_sum_loop(
                Id, Neighbors, Parent,
                float(Id) + InS, 1.0 + InW,
                undefined, 0
            )
    end.

push_sum_loop(Id, Neighbors, Parent, S, W,
              PreviousRatio, StableCount) ->
    Alive = live_neighbors(Neighbors),
    case Alive of
        [] ->
            Ratio = S / W,
            Parent ! {push_sum_status, Id, Ratio, true},
            push_sum_isolated(Id, Neighbors, Parent, S, W);
        _ ->
            SendS = S / 2.0,
            SendW = W / 2.0,
            Target = random_neighbor(Alive),
            send_with_link_failure(Target, {push_sum, SendS, SendW}),

            push_sum_await_pair(
                Id, Neighbors, Parent, SendS, SendW,
                PreviousRatio, StableCount
            )
    end.

push_sum_await_pair(Id, Neighbors, Parent, S, W,
                     PreviousRatio, StableCount) ->
    receive
        {push_sum, InS, InW} ->
            NewS = S + InS,
            NewW = W + InW,
            Ratio = NewS / NewW,
            NewStableCount = case PreviousRatio of
                undefined ->
                    0;
                Prev ->
                    case abs(Ratio - Prev) =< ?PUSH_SUM_EPS of
                        true -> StableCount + 1;
                        false -> 0
                    end
            end,
            Stable = NewStableCount >= ?PUSH_SUM_STABLE_CHECKS,
            Parent ! {push_sum_status, Id, Ratio, Stable},
            push_sum_loop(
                Id, Neighbors, Parent, NewS, NewW,
                Ratio, NewStableCount
            )
    after 20 ->
        push_sum_await_pair(
            Id, Neighbors, Parent, S, W,
            PreviousRatio, StableCount
        )
    end.

push_sum_isolated(Id, Neighbors, Parent, S, W) ->
    receive
        {push_sum, InS, InW} ->
            NewS = S + InS,
            NewW = W + InW,
            Ratio = NewS / NewW,
            Parent ! {push_sum_status, Id, Ratio, true},
            push_sum_loop(
                Id, Neighbors, Parent,
                NewS, NewW, Ratio, ?PUSH_SUM_STABLE_CHECKS
            )
    end.
