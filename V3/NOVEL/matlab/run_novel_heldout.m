function run_novel_heldout(variant, scenario)
% RUN_NOVEL_HELDOUT  Monte Carlo setting (Random, 55%) on held-out seeds 2001-2100.
%   run_novel_heldout()                   every part (NOVEL, GREEDY-FLEET, GREEDY)
%   run_novel_heldout(variant, scenario)  one part
%   variant: 'NOVEL', 'GREEDY-FLEET' or 'GREEDY' (affected tasks only).
%   Same recipe and seeds as studies/heldout_seeds/run_heldout_study.m.
%   Writes NOVEL/results/heldout/runs_<variant>_<scenario>.csv.

if nargin == 0
    for v = {'NOVEL', 'GREEDY-FLEET', 'GREEDY'}
        for s = {'small', 'large'}
            run_novel_heldout(v{1}, s{1});
        end
    end
    return;
end

HELDOUT_SEEDS = 2001:2100;
novelDir = fileparts(fileparts(mfilename('fullpath')));
v3Dir = fileparts(novelDir);
addpath(fullfile(v3Dir, 'shared', 'config'), fullfile(v3Dir, 'shared', 'generators'));
cfgExp = experiment_config();
mc = cfgExp.montecarlo;
assert(isempty(intersect(HELDOUT_SEEDS, [cfgExp.attack.seeds, mc.seeds])), 'Seeds are not held out.');

for r = numel(HELDOUT_SEEDS):-1:1
    seed = HELDOUT_SEEDS(r);
    atkSeed = seed + cfgExp.seeding.attackSeedOffset;
    c = common_config('bdtr', scenario, seed);
    c.attackTimingSec = mc.timingWindowSec;
    c.capabilityChanges = generate_attack_events(c, mc.strength, mc.strategyCode, atkSeed, mc.timingWindow);
    items(r) = struct('scenario', scenario, 'experiment', 'heldout', 'runIndex', r, 'seed', seed, ...
        'instanceSeed', seed, 'attackSeed', atkSeed, 'strategyLabel', mc.strategyLabel, ...
        'strategyCode', mc.strategyCode, 'strength', mc.strength, ...
        'realisedSlots', numel(c.capabilityChanges), 'cfg', c); %#ok<AGROW>
end
T = novel_run_cases(items(:), variant, mc.timingWindowSec, struct());

outDir = fullfile(novelDir, 'results', 'heldout');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s.csv', lower(variant), scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows), mean completion %.2f%%\n', outFile, height(T), 100 * mean(T.completionRate));
end
