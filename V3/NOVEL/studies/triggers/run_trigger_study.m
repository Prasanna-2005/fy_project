function run_trigger_study(scenario, trigger, method, seedFrom, seedTo, tag)
% RUN_TRIGGER_STUDY  Fresh-seed comparison (seeds 4001-4300, Monte Carlo setting:
%   Random, 55%) of whole-fleet greedy and NOVEL under the same replanning triggers.
%   run_trigger_study(scenario, trigger, method, seedFrom, seedTo, tag)
%   scenario: 'small' | 'large'
%   trigger:  'fail' (payload failures only), 'release' (failures + each release),
%             'p60', 'p30', 'p10' (failures + every 60, 30, 10 s)
%   method:   'NOVEL' | 'GREEDY-FLEET' (both through novel_sim), or an ablation name:
%             'DROP-ONLY', 'LNS-ONLY', 'REGRETK1', 'NO-SCARCITY', 'NO-CAPACITY'
%   Seeds are split into ranges so several MATLAB processes can run in parallel.
%   Writes NOVEL/studies/triggers/results/parts/<method>_<trigger>_<scenario>_<tag>.csv
SEEDS_ALL = 4001:4300;
seeds = seedFrom:seedTo;
assert(all(ismember(seeds, SEEDS_ALL)), 'Seeds must be within 4001-4300.');
here = fileparts(mfilename('fullpath'));
novelDir = fileparts(fileparts(here));
v3 = fileparts(novelDir);
addpath(fullfile(novelDir, 'matlab'), fullfile(v3, 'shared', 'config'), fullfile(v3, 'shared', 'generators'));
cfgExp = experiment_config();
mc = cfgExp.montecarlo;
assert(isempty(intersect(SEEDS_ALL, [cfgExp.attack.seeds, mc.seeds, 2001:2100, 3001:3030])), 'Seeds are not fresh.');

opts = struct();
algo = method;
switch method
    case 'DROP-ONLY',   algo = 'NOVEL'; opts = struct('useLNS', false);
    case 'LNS-ONLY',    algo = 'NOVEL'; opts = struct('useDrop', false);
    case 'REGRETK1',    algo = 'NOVEL'; opts = struct('regretK', 1);
    case 'NO-SCARCITY', algo = 'NOVEL'; opts = struct('useScarcity', false);
    case 'NO-CAPACITY', algo = 'NOVEL'; opts = struct('capacityMode', 'off');
end

for r = numel(seeds):-1:1
    seed = seeds(r);
    atkSeed = seed + cfgExp.seeding.attackSeedOffset;
    c = common_config('bdtr', scenario, seed);
    c.attackTimingSec = mc.timingWindowSec;
    c.capabilityChanges = generate_attack_events(c, mc.strength, mc.strategyCode, atkSeed, mc.timingWindow);
    c.replanOnRelease = strcmp(trigger, 'release');
    c.replanEverySec = 0;
    if startsWith(trigger, 'p'), c.replanEverySec = str2double(trigger(2:end)); end
    items(r) = struct('scenario', scenario, 'experiment', ['fresh_' trigger], 'runIndex', r, 'seed', seed, ...
        'instanceSeed', seed, 'attackSeed', atkSeed, 'strategyLabel', mc.strategyLabel, ...
        'strategyCode', mc.strategyCode, 'strength', mc.strength, ...
        'realisedSlots', numel(c.capabilityChanges), 'cfg', c); %#ok<AGROW>
end
T = novel_run_cases(items(:), algo, mc.timingWindowSec, opts);
T.algorithm = repmat(string(method), height(T), 1);
T.trigger = repmat(string(trigger), height(T), 1);
outDir = fullfile(here, 'results', 'parts');
if ~exist(outDir, 'dir'), mkdir(outDir); end
writetable(T, fullfile(outDir, sprintf('%s_%s_%s_%s.csv', lower(method), trigger, scenario, tag)));
fprintf('[DONE] %s %s %s %s: %d rows, mean completion %.2f%%\n', method, trigger, scenario, tag, height(T), 100 * mean(T.completionRate));
end
