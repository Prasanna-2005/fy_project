function run_trigger_control_study(arm, scenario)
% RUN_TRIGGER_CONTROL_STUDY  How much of STAR's gain is recovery, and how much is replanning?
%   run_trigger_control_study()               every part, one after another
%   run_trigger_control_study(arm, scenario)  one part
%   Arms:
%     'NOFAIL'    BDTR start, no failures, so no method ever replans
%     'BDTR_NULL' harmless failures, BDTR replans
%     'STAR_NULL' harmless failures, STAR replans
%   A harmless failure removes a dummy payload ('Dummy') that no task needs, from
%   the same UAV at the same time as the real failure. Each method is triggered at
%   the usual moments, but no capability is lost. No algorithm code is changed.
%   Uses the 300 Monte Carlo cases per scenario (V2/shared/datasets, read only).
%   Writes V2/studies/trigger_control/results/runs_<arm>_<scenario>.csv.

if nargin == 0
    for a = {'NOFAIL', 'BDTR_NULL', 'STAR_NULL'}
        for s = {'small', 'large'}
            run_trigger_control_study(a{1}, s{1});
        end
    end
    return;
end

studyDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(studyDir));
addpath(fullfile(v2Dir, 'shared', 'config'), fullfile(v2Dir, 'studies', 'common'));
cfgExp = experiment_config();
ds = load(fullfile(cfgExp.paths.datasetsDir, sprintf('mc_%s.mat', scenario)), 'runs');
items = ds.runs(:);

for r = 1:numel(items)
    cc = items(r).cfg.capabilityChanges;
    if strcmp(arm, 'NOFAIL')
        cc = cc([]);
    else
        % One dummy payload per event, so every event really fires.
        for k = 1:numel(cc)
            name = sprintf('Dummy%d', k);
            u = cc(k).uavIndex;
            items(r).cfg.uav(u).capabilities{end + 1} = name;
            cc(k).capability = name;
        end
    end
    items(r).cfg.capabilityChanges = cc;
end

algo = 'BDTR';
if strcmp(arm, 'STAR_NULL'), algo = 'STAR'; end
T = run_study_cases(items, algo, cfgExp.montecarlo.timingWindowSec);
T.arm = repmat(string(arm), height(T), 1);

outDir = fullfile(studyDir, 'results');
if ~exist(outDir, 'dir'), mkdir(outDir); end
outFile = fullfile(outDir, sprintf('runs_%s_%s.csv', lower(arm), scenario));
writetable(T, outFile);
fprintf('[DONE] %s (%d rows)\n', outFile, height(T));
end
