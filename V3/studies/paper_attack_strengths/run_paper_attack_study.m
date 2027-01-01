function run_paper_attack_study(algo, scenario)
% RUN_PAPER_ATTACK_STUDY  Attack sweep at the BDTR paper's 20/30/40% strengths.
%   run_paper_attack_study()               every part, one after another
%   run_paper_attack_study(algo, scenario) one part; algo is 'BDTR', 'STAR',
%       'NONE' (do nothing) or 'NOFAIL' (BDTR with no payload failures);
%       scenario is 'small' or 'large'. Parts can run in separate processes.
%
%   Settings come from cfg.paperAttack in experiment_config.m, which the main
%   experiments ignore. Seeds, tasks, start, attack window and recipe are those of
%   V2/shared/generators/generate_datasets.m. Cases are built in memory, so
%   V2/shared/datasets and the main results are not touched.
%   Writes only V2/studies/paper_attack_strengths/results/runs_<algo>_<scenario>.csv.
%   Then run: V2/studies/review_stats/analyse.py (summary, statistics, plots).

if nargin == 0
    for a = {'BDTR', 'STAR', 'NONE', 'NOFAIL'}
        for s = {'small', 'large'}
            run_paper_attack_study(a{1}, s{1});
        end
    end
    return;
end

studyDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(studyDir));
addpath(fullfile(v2Dir, 'shared', 'config'), fullfile(v2Dir, 'shared', 'generators'), ...
    fullfile(v2Dir, 'studies', 'common'));
cfgExp = experiment_config();
window = cfgExp.attack.timingWindowSec;

items = buildCases(cfgExp, scenario);
if strcmp(algo, 'NOFAIL')
    items = items(strcmp({items.strategyCode}, 'random') & [items.strength] == 0.40);
    for r = 1:numel(items)
        items(r).cfg.capabilityChanges = items(r).cfg.capabilityChanges([]);
        items(r).strength = 0; items(r).realisedSlots = 0;
        items(r).strategyLabel = 'None'; items(r).strategyCode = 'none';
    end
    T = run_study_cases(items, 'BDTR', window);
    N = run_study_cases(items, 'NONE', window);
    assert(isequal(T.nCompleted, N.nCompleted) && isequal(T.thetaMeanMission, N.thetaMeanMission), ...
        'With no failures, the do-nothing reference must equal BDTR.');
    fprintf('[PASS] do_nothing_sim equals BDTR on %d no-failure runs.\n', height(T));
else
    T = run_study_cases(items, algo, window);
end

outDir = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s.csv', lower(algo), scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end

function items = buildCases(cfgExp, scenario)
% Same recipe as generate_datasets.m, with the paper's strengths.
pa = cfgExp.paperAttack;
items = struct('scenario', {}, 'experiment', {}, 'runIndex', {}, 'seed', {}, 'instanceSeed', {}, ...
    'attackSeed', {}, 'strategyLabel', {}, 'strategyCode', {}, 'strength', {}, 'realisedSlots', {}, 'cfg', {});
for st = cfgExp.strategies
    for k = 1:numel(pa.strengths)
        for r = 1:cfgExp.attack.nReps
            seed = cfgExp.attack.seeds(r);
            instSeed = seed + cfgExp.seeding.instanceSeedOffset;
            atkSeed = seed + cfgExp.seeding.attackSeedOffset;
            rng(instSeed, cfgExp.seeding.rngAlgorithm);
            c = common_config('bdtr', scenario, instSeed);
            c.attackTimingSec = cfgExp.attack.timingWindowSec;
            rng(atkSeed, cfgExp.seeding.rngAlgorithm);
            c.capabilityChanges = generate_attack_events(c, pa.strengths(k), st.code, atkSeed, ...
                cfgExp.attack.timingWindow);
            assert(numel(c.capabilityChanges) == pa.realisedSlots.(scenario)(k), 'Slot count mismatch.');
            items(end + 1) = struct('scenario', scenario, 'experiment', 'paper_attack', 'runIndex', r, ...
                'seed', seed, 'instanceSeed', instSeed, 'attackSeed', atkSeed, 'strategyLabel', st.label, ...
                'strategyCode', st.code, 'strength', pa.strengths(k), ...
                'realisedSlots', numel(c.capabilityChanges), 'cfg', c); %#ok<AGROW>
        end
    end
end
end
