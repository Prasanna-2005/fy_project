function items = novel_tuning_items(scenario, seeds)
% NOVEL_TUNING_ITEMS  Monte Carlo setting (Random, 55%) on tuning seeds only.
%   Tuning seeds 3001-3030 are disjoint from attack (1-30), MC (1001-1300) and
%   held-out (2001-2100) seeds. Same recipe as studies/heldout_seeds.
v3 = fileparts(fileparts(fileparts(mfilename('fullpath'))));   % V3 folder
addpath(fullfile(v3, 'shared', 'config'), fullfile(v3, 'shared', 'generators'));
cfgExp = experiment_config();
mc = cfgExp.montecarlo;
assert(isempty(intersect(seeds, [cfgExp.attack.seeds, mc.seeds, 2001:2100])), 'Tuning seeds overlap evaluation seeds.');
for r = numel(seeds):-1:1
    seed = seeds(r);
    atkSeed = seed + cfgExp.seeding.attackSeedOffset;
    c = common_config('bdtr', scenario, seed);
    c.attackTimingSec = mc.timingWindowSec;
    c.capabilityChanges = generate_attack_events(c, mc.strength, mc.strategyCode, atkSeed, mc.timingWindow);
    items(r) = struct('scenario', scenario, 'experiment', 'tuning', 'runIndex', r, 'seed', seed, ...
        'instanceSeed', seed, 'attackSeed', atkSeed, 'strategyLabel', mc.strategyLabel, ...
        'strategyCode', mc.strategyCode, 'strength', mc.strength, ...
        'realisedSlots', numel(c.capabilityChanges), 'cfg', c);
end
end
