function [uavs, tasks, planLog] = plain_lns_plan(uavs, tasks, U, t, cfg, opts)
% PLAIN_LNS_PLAN  Equal-compute baseline: plain ruin-and-recreate from the greedy plan.
%   1. Measure the work NOVEL would spend on this same state (novel_plan_counted on a
%      copy; its result is discarded). The measurement is not counted as baseline work.
%   2. Run novel_plan_counted with: greedy start, no ejection step, random removal only,
%      cheapest insertion (regretK = 1), no scarce-payload protection, no capacity
%      penalty, the same acceptance rule (more on-time tasks, tie: more slack), and
%      the same "never worse than the greedy start" fallback.
%   3. The LNS budget of 2000 queue evaluations is lifted; instead the LNS stops once
%      the baseline's total work (greedy start + evaluations + LNS) reaches NOVEL's
%      total work on this state. The check is made before each iteration, so the last
%      iteration can overshoot the target a little.
if nargin < 6, opts = struct(); end %#ok<INUSD>
tStart = tic;
[~, ~, nLog] = novel_plan_counted(uavs, tasks, U, t, cfg, struct());
target = nLog.work.total;
tStart = tic;   % plan time excludes the measurement of NOVEL's work
o = struct('useDrop', false, 'regretK', 1, 'useScarcity', false, 'capacityMode', 'off', ...
    'lnsOperators', {{'random'}}, 'timeBudgetMs', 1e12, 'totalWorkLimit', max(target, 1));
[uavs, tasks, planLog] = novel_plan_counted(uavs, tasks, U, t, cfg, o);
planLog.elapsed_ms = toc(tStart) * 1000;   % excludes the measurement of NOVEL's work
planLog.work.target = target;
planLog.work.novelGreedy = nLog.work.greedy;
planLog.work.novelDrop = nLog.work.drop;
planLog.work.novelLns = nLog.work.lns;
end

