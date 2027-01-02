function run_final_study(scenario, trigger, method, seedFrom, seedTo, tag)
% RUN_FINAL_STUDY  Equal-compute baselines and ablations on fresh seeds 4001-4300.
%   run_final_study(scenario, trigger, method, seedFrom, seedTo, tag)
%   scenario: 'small' | 'large'
%   trigger:  'release' (failures + each release) or 'p10' (failures + every 10 s)
%   method:   'NOVEL', 'GREEDY-FLEET', 'MS-GREEDY', 'PLAIN-LNS',
%             'DROP-ONLY', 'LNS-ONLY', 'REGRETK1', 'NO-SCARCITY', 'NO-CAPACITY'
%   All methods run through baseline_sim, a copy of novel_sim that records the
%   deterministic work count (queue evaluations) of every planner call.
%   Same missions as studies/triggers (Monte Carlo setting: Random, 55%).
%   Writes NOVEL/studies/final/results/parts/<method>_<trigger>_<scenario>_<tag>.csv
%   A part that already exists is not recomputed by the launcher.
SEEDS_ALL = 4001:4300;
seeds = seedFrom:seedTo;
assert(all(ismember(seeds, SEEDS_ALL)), 'Seeds must be within 4001-4300.');
here = fileparts(mfilename('fullpath'));
novelDir = fileparts(fileparts(here));
v3 = fileparts(novelDir);
addpath(fullfile(novelDir, 'matlab'), fullfile(novelDir, 'matlab', 'baselines'), ...
    fullfile(v3, 'shared', 'config'), fullfile(v3, 'shared', 'generators'), fullfile(v3, 'shared', 'metrics'), fullfile(v3, 'BDTR', 'matlab'));
cfgExp = experiment_config();
mc = cfgExp.montecarlo;

opts = struct();
switch method
    case 'NOVEL',       mode = 'novel';
    case 'GREEDY-FLEET', mode = 'greedy-fleet';
    case 'MS-GREEDY',   mode = 'ms-greedy';
    case 'PLAIN-LNS',   mode = 'plain-lns';
    case 'DROP-ONLY',   mode = 'novel'; opts = struct('useLNS', false);
    case 'LNS-ONLY',    mode = 'novel'; opts = struct('useDrop', false);
    case 'REGRETK1',    mode = 'novel'; opts = struct('regretK', 1);
    case 'NO-SCARCITY', mode = 'novel'; opts = struct('useScarcity', false);
    case 'NO-CAPACITY', mode = 'novel'; opts = struct('capacityMode', 'off');
    otherwise, error('run_final_study:method', 'Unknown method %s', method);
end

rows = cell(numel(seeds), 1);
t0 = tic;
for r = 1:numel(seeds)
    seed = seeds(r);
    atkSeed = seed + cfgExp.seeding.attackSeedOffset;
    c = common_config('bdtr', scenario, seed);
    c.attackTimingSec = mc.timingWindowSec;
    c.capabilityChanges = generate_attack_events(c, mc.strength, mc.strategyCode, atkSeed, mc.timingWindow);
    c.replanOnRelease = strcmp(trigger, 'release');
    c.replanEverySec = 0;
    if startsWith(trigger, 'p'), c.replanEverySec = str2double(trigger(2:end)); end
    c.logTrace = true;
    c.novelSeed = seed;
    res = baseline_sim(c, mode, opts);
    m = res.metrics;
    pe = paper_exact_metrics(res, c);
    w = res.work;
    row = struct('algorithm', string(method), 'scenario', string(scenario), 'trigger', string(trigger), ...
        'seed', seed, 'completionRate', m.completionRate, 'nCompleted', m.nCompleted, ...
        'nDeadlineMiss', m.nDeadlineMiss, 'solver_ms_median', m.solver_ms_median, 'solver_ms_p95', m.solver_ms_p95, ...
        'R_task', pe.R_task, 'R_time', pe.R_time, 'CRI', pe.CRI, ...
        'nPlanCalls', numel(w.total), 'work_mean', mean(w.total), 'work_median', median(w.total), ...
        'work_sum', sum(w.total), 'target_mean', mean(w.target, 'omitnan'), ...
        'novel_greedy_mean', mean(w.novelGreedy, 'omitnan'), 'novel_drop_mean', mean(w.novelDrop, 'omitnan'), ...
        'novel_lns_mean', mean(w.novelLns, 'omitnan'), 'starts_mean', mean(w.starts, 'omitnan'));
    st = {res.tasks.status};
    unfinished = mean(~strcmp(st, 'complete') & ~strcmp(st, 'failed'));
    assert(abs(m.completionRate + m.failedRate + unfinished - 1) < 1e-9, 'Outcome conservation failed.');
    rows{r} = struct2table(row);
    if mod(r, 10) == 0 || r == numel(seeds)
        fprintf('  [%s | %s | %s] %d/%d (%.0f s)\n', method, trigger, scenario, r, numel(seeds), toc(t0));
    end
end
T = vertcat(rows{:});
outDir = fullfile(here, 'results', 'parts');
if ~exist(outDir, 'dir'), mkdir(outDir); end
writetable(T, fullfile(outDir, sprintf('%s_%s_%s_%s.csv', lower(method), trigger, scenario, tag)));
fprintf('[DONE] %s %s %s %s: %d rows, mean completion %.2f%%\n', method, trigger, scenario, tag, height(T), 100 * mean(T.completionRate));
end
