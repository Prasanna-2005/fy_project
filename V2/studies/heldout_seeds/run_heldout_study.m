function run_heldout_study(algo, scenario)
% RUN_HELDOUT_STUDY  Monte Carlo setting (Random, 55%) on seeds never used before.
%   run_heldout_study()               every part, one after another
%   run_heldout_study(algo, scenario) one part; algo is 'BDTR', 'STAR', 'GREEDY' or 'GREEDY-FLEET'
%
%   Why: STAR's components were chosen from ablations on attack seeds 1-30, and
%   Monte Carlo seeds 1001-1300 were viewed during development. Seeds 2001-2100
%   were not used for any design choice. Same recipe as generate_datasets.m.
%   Writes V2/studies/heldout_seeds/results/runs_<algo>_<scenario>.csv.

if nargin == 0
    for a = {'BDTR', 'STAR', 'GREEDY', 'GREEDY-FLEET'}
        for s = {'small', 'large'}
            run_heldout_study(a{1}, s{1});
        end
    end
    return;
end

HELDOUT_SEEDS = 2001:2100;
studyDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(studyDir));
addpath(fullfile(v2Dir, 'shared', 'config'), fullfile(v2Dir, 'shared', 'generators'), ...
    fullfile(v2Dir, 'studies', 'common'));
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
        'realisedSlots', numel(c.capabilityChanges), 'cfg', c);
end
T = run_study_cases(items(:), algo, mc.timingWindowSec);

outDir = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s.csv', lower(algo), scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end
