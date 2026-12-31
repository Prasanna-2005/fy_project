function demo_validate_logging()
% DEMO_VALIDATE_LOGGING  Prove cfg.logTrace does not change sim metrics.
%   Runs Small and Large Monte Carlo seed 1001 and Attack seed 1 (Random, 0.55)
%   for BDTR and STAR, with logging off vs on, and compares every deterministic
%   metric plus task outcomes.

thisDir = fileparts(mfilename('fullpath'));
v2Dir = fileparts(fileparts(thisDir));
addpath(thisDir);
addpath(fullfile(v2Dir, 'shared', 'config'));
addpath(fullfile(v2Dir, 'shared', 'metrics'));

bdtrDir = fullfile(v2Dir, 'BDTR', 'matlab');
starDir = fullfile(v2Dir, 'STAR', 'matlab');
dsDir = fullfile(v2Dir, 'shared', 'datasets');

w1 = warning('off', 'MATLAB:dispatcher:nameConflict');
w2 = warning('off', 'MATLAB:mpath:nameNonexistentOrNotADirectory');
cleanupWarn = onCleanup(@() restoreValWarnings(w1, w2)); %#ok<NASGU>

cases = { ...
    struct('file', 'mc_small.mat', 'index', 1, 'label', 'MC Small seed 1001'), ...
    struct('file', 'mc_large.mat', 'index', 1, 'label', 'MC Large seed 1001'), ...
    struct('file', 'attack_small.mat', 'index', [1, 1, 2], 'label', 'Attack Small seed 1 Random 0.55'), ...
    struct('file', 'attack_large.mat', 'index', [1, 1, 2], 'label', 'Attack Large seed 1 Random 0.55') ...
    };

nFail = 0;
nPass = 0;
fprintf('============================================================\n');
fprintf('  LOG TRACE ON vs OFF  (identical metrics required)\n');
fprintf('============================================================\n');

for c = 1:numel(cases)
    item = cases{c};
    matPath = fullfile(dsDir, item.file);
    loaded = load(matPath, 'runs');
    if numel(item.index) == 1
        cfg = loaded.runs(item.index).cfg;
    else
        cfg = loaded.runs(item.index(1), item.index(2), item.index(3)).cfg;
    end

    for algo = {'bdtr', 'star'}
        which = algo{1};
        cfgOff = cfg;
        cfgOn = cfg;
        cfgOn.logTrace = true;

        resOff = runAlgo(cfgOff, which, bdtrDir, starDir);
        resOn = runAlgo(cfgOn, which, bdtrDir, starDir);

        [ok, msg] = compareResults(resOff, resOn);
        tag = sprintf('%s | %s', item.label, upper(which));
        if ok
            nPass = nPass + 1;
            fprintf('[PASS] %s\n', tag);
        else
            nFail = nFail + 1;
            fprintf('[FAIL] %s -- %s\n', tag, msg);
        end
        if ~isfield(resOn, 'trace') || isempty(resOn.trace) || resOn.trace.n < 1
            nFail = nFail + 1;
            fprintf('[FAIL] %s -- logging on produced no trace\n', tag);
        end
        if isfield(resOff, 'trace')
            nFail = nFail + 1;
            fprintf('[FAIL] %s -- logging off unexpectedly wrote a trace\n', tag);
        end
    end
end

fprintf('------------------------------------------------------------\n');
fprintf('Passed comparisons: %d    Failures: %d\n', nPass, nFail);
if nFail > 0
    error('demo_validate_logging:mismatch', 'Logging changed simulation outputs.');
end
fprintf('All logging on/off comparisons matched.\n');
end

function result = runAlgo(cfg, which, bdtrDir, starDir)
if strcmp(which, 'bdtr')
    if contains(path, starDir)
        rmpath(starDir);
    end
    addpath(bdtrDir);
    clear sim;
    result = sim(cfg, 'bdtr');
else
    if contains(path, bdtrDir)
        rmpath(bdtrDir);
    end
    addpath(starDir);
    clear sim;
    result = sim(cfg, 'star-realloc');
end
end

function [ok, msg] = compareResults(a, b)
ok = true;
msg = '';

skip = {'solver_ms_median', 'solver_ms_p95', 'solver_ms_total'};
fa = fieldnames(a.metrics);
fb = fieldnames(b.metrics);
if ~isequal(sort(fa), sort(fb))
    ok = false;
    msg = 'metric field names differ';
    return;
end
for i = 1:numel(fa)
    name = fa{i};
    if any(strcmp(name, skip))
        continue;
    end
    va = a.metrics.(name);
    vb = b.metrics.(name);
    if isnumeric(va) && isnumeric(vb)
        if ~isequaln(va, vb)
            ok = false;
            msg = sprintf('metric %s differs: %s vs %s', name, mat2str(va), mat2str(vb));
            return;
        end
    elseif ~isequaln(va, vb)
        ok = false;
        msg = sprintf('metric %s differs', name);
        return;
    end
end

if numel(a.tasks) ~= numel(b.tasks)
    ok = false;
    msg = 'task count differs';
    return;
end
for j = 1:numel(a.tasks)
    if ~strcmp(a.tasks(j).status, b.tasks(j).status) ...
            || a.tasks(j).assignedUAV ~= b.tasks(j).assignedUAV ...
            || ~isequaln(a.tasks(j).completeTime, b.tasks(j).completeTime)
        ok = false;
        msg = sprintf('task %d outcome differs', j);
        return;
    end
end

if numel(a.events) ~= numel(b.events)
    ok = false;
    msg = sprintf('event count differs (%d vs %d)', numel(a.events), numel(b.events));
    return;
end
for e = 1:numel(a.events)
    if a.events(e).time ~= b.events(e).time ...
            || a.events(e).taskIdx ~= b.events(e).taskIdx ...
            || a.events(e).oldUAV ~= b.events(e).oldUAV ...
            || a.events(e).newUAV ~= b.events(e).newUAV ...
            || ~strcmp(a.events(e).trigger, b.events(e).trigger)
        ok = false;
        msg = sprintf('event %d differs', e);
        return;
    end
end
end

function restoreValWarnings(w1, w2)
warning(w1);
warning(w2);
end
