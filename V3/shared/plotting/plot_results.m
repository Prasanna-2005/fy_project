function plot_results(algoName, experimentFilter, outPlotDir)
% PLOT_RESULTS  Algorithm-agnostic plot generator for benchmark outputs.
%
% Usage:
%   plot_results("BDTR")               % generates Figures 1-4 from BDTR/results/
%   plot_results("BDTR", "attack")     % optional: only attack figures (Fig 1 & Fig 4)
%   plot_results("BDTR", "montecarlo") % optional: only Monte Carlo figures (Fig 2 & Fig 3)
%
%   plot_results("BDTR", "all", outDir) % optional: write to another folder
%
% R_task, R_time and CRI are the BDTR paper's Eqs. 5-7 (V2/shared/metrics/README.md).
% Reads only shared/config/experiment_config.m and <ALGO>/results/.
% Never reruns any simulation. Writes 300 dpi PNG files to <ALGO>/plots/.
%
% "Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the
% required payload could finish the task if it had nothing else to do, flying straight from
% its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are
% excluded, so the feasible denominator is as large as possible. Feasible completion
% therefore means completion over tasks that were not provably impossible, not completion
% over truly achievable tasks. This definition is identical for both algorithms, and raw
% completion remains the headline metric.

if nargin < 1 || isempty(algoName)
    error('plot_results:missingAlgo', 'Algorithm name is required, e.g., plot_results("BDTR").');
end
if nargin < 2 || isempty(experimentFilter)
    experimentFilter = "all";
end

algoStr = char(string(algoName));
expMode = lower(string(experimentFilter));
if ~ismember(expMode, ["all", "attack", "montecarlo"])
    error('plot_results:badFilter', 'experimentFilter must be "all", "attack", or "montecarlo".');
end

plotDir   = fileparts(mfilename('fullpath'));
sharedDir = fileparts(plotDir);
addpath(fullfile(sharedDir, 'config'));
cfgExp    = experiment_config();

algoResultsDir = fullfile(cfgExp.paths.rootDir, algoStr, 'results');
if ~exist(algoResultsDir, 'dir')
    error('plot_results:missingAlgoResults', ...
        'Results directory does not exist for algorithm "%s": %s', algoStr, algoResultsDir);
end

needAttack = (expMode == "all") || (expMode == "attack");
needMC     = (expMode == "all") || (expMode == "montecarlo");

atkTable    = table();
mcTable     = table();
missingList = {};

if needAttack
    atkDir = fullfile(algoResultsDir, 'attack');
    atkCsv = locateExperimentCsv(atkDir, 'attack');
    if isempty(atkCsv)
        missingList{end+1} = fullfile(atkDir, '*_attack_runs.csv'); %#ok<AGROW>
    else
        atkTable = readtable(atkCsv, 'TextType', 'string');
        validateAttackTable(atkTable, cfgExp, atkCsv);
    end
end

if needMC
    mcDir = fullfile(algoResultsDir, 'montecarlo');
    mcCsv = locateExperimentCsv(mcDir, 'montecarlo');
    if isempty(mcCsv)
        missingList{end+1} = fullfile(mcDir, '*_mc_runs.csv'); %#ok<AGROW>
    else
        mcTable = readtable(mcCsv, 'TextType', 'string');
        validateMCTable(mcTable, cfgExp, mcCsv);
    end
end

if ~isempty(missingList)
    error('plot_results:incompleteResults', ...
        'Missing required results for "%s": %s', algoStr, strjoin(missingList, '; '));
end

if nargin < 3 || isempty(outPlotDir)
    outPlotDir = fullfile(cfgExp.paths.rootDir, algoStr, 'plots');
end
if ~exist(outPlotDir, 'dir')
    mkdir(outPlotDir);
end

writtenFiles = {};

if needAttack
    f1 = plotFig1AttackHeatmap(atkTable, cfgExp, algoStr, outPlotDir);
    writtenFiles = [writtenFiles, f1]; %#ok<AGROW>
end

if needMC
    f2 = plotFig2MCDistributions(mcTable, cfgExp, algoStr, outPlotDir);
    f3 = plotFig3MCMetrics(mcTable, cfgExp, outPlotDir, algoStr);
    writtenFiles = [writtenFiles, f2, f3]; %#ok<AGROW>
end

if needAttack
    f4 = plotFig4CriVsAttack(atkTable, cfgExp, outPlotDir, algoStr);
    writtenFiles = [writtenFiles, f4]; %#ok<AGROW>
end

fprintf('\n====================================================================================\n');
fprintf('  PLOT_RESULTS SUMMARY (%s | mode: %s | colormap: %s)\n', algoStr, expMode, cfgExp.plotting.colormap);
fprintf('====================================================================================\n');
fprintf('Written files (%d):\n', numel(writtenFiles));
for i = 1:numel(writtenFiles)
    fprintf('  - %s\n', writtenFiles{i});
end
fprintf('Missing results: none\n\n');
end

%% ======================= INPUT LOCATORS & VALIDATORS =======================

function csvPath = locateExperimentCsv(expDir, expKind)
    csvPath = '';
    if ~exist(expDir, 'dir')
        return;
    end
    if strcmp(expKind, 'attack')
        csvMatches = dir(fullfile(expDir, '*attack*.csv'));
    else
        csvMatches = dir(fullfile(expDir, '*mc*.csv'));
    end
    if isempty(csvMatches)
        csvMatches = dir(fullfile(expDir, '*.csv'));
    end
    if ~isempty(csvMatches)
        csvPath = fullfile(expDir, csvMatches(1).name);
    end
end

function validateAttackTable(T, cfgExp, csvPath)
    reqCols = {'scenario', 'strategy_label', 'strategy_code', 'strength', 'seed', ...
               cfgExp.metrics.primary, 'CRI'};
    for i = 1:numel(reqCols)
        if ~ismember(reqCols{i}, T.Properties.VariableNames)
            error('plot_results:missingColumn', 'Column "%s" missing in %s.', reqCols{i}, csvPath);
        end
    end
    expectedRows = numel(cfgExp.scenarios.names) * numel(cfgExp.strategies) * ...
                   numel(cfgExp.attack.strengths) * cfgExp.attack.nReps;
    if height(T) ~= expectedRows
        error('plot_results:incompleteAttackRows', ...
            'Expected %d rows in %s, found %d.', expectedRows, csvPath, height(T));
    end
end

function validateMCTable(T, cfgExp, csvPath)
    reqCols = [{'scenario', 'strategy_code', 'strength', 'seed', cfgExp.metrics.primary}, ...
               {'completionRateFeasible', 'nCompleted', 'nImpossible', 'nDeadlineMiss', 'nUnfinished', 'R_task', 'R_time', 'CRI'}];
    for i = 1:numel(reqCols)
        if ~ismember(reqCols{i}, T.Properties.VariableNames)
            error('plot_results:missingColumn', 'Column "%s" missing in %s.', reqCols{i}, csvPath);
        end
    end
    expectedRows = numel(cfgExp.scenarios.names) * cfgExp.montecarlo.nRuns;
    if height(T) ~= expectedRows
        error('plot_results:incompleteMCRows', ...
            'Expected %d rows in %s, found %d.', expectedRows, csvPath, height(T));
    end
end

%% ======================= FIGURE 1: ATTACK HEATMAP =======================

function files = plotFig1AttackHeatmap(T, cfgExp, algoStr, outDir)
    metricName  = cfgExp.metrics.primary;
    stratLabels = {cfgExp.strategies.label};
    stratCodes  = {cfgExp.strategies.code};
    strengths   = cfgExp.attack.strengths;
    scenarios   = cfgExp.scenarios.names;

    nR = numel(stratCodes);
    nC = numel(strengths);
    meanMats = cell(1, numel(scenarios));
    stdMats  = cell(1, numel(scenarios));

    globalMin = inf;
    globalMax = -inf;

    for si = 1:numel(scenarios)
        sc = scenarios{si};
        M = zeros(nR, nC);
        S = zeros(nR, nC);
        for ri = 1:nR
            for ci = 1:nC
                mask = strcmpi(T.scenario, sc) & ...
                       strcmpi(T.strategy_code, stratCodes{ri}) & ...
                       abs(T.strength - strengths(ci)) < 1e-9;
                vals = T.(metricName)(mask) * 100;
                if numel(vals) ~= cfgExp.attack.nReps
                    error('plot_results:missingAttackCell', ...
                        'Expected %d runs for %s/%s/%.2f, got %d.', ...
                        cfgExp.attack.nReps, sc, stratCodes{ri}, strengths(ci), numel(vals));
                end
                M(ri, ci) = mean(vals);
                S(ri, ci) = std(vals);
            end
        end
        meanMats{si} = M;
        stdMats{si}  = S;
        globalMin = min(globalMin, min(M(:)));
        globalMax = max(globalMax, max(M(:)));
    end

    cLow  = max(0, floor(globalMin - 1));
    cHigh = min(100, ceil(globalMax + 1));
    if cHigh <= cLow
        cLow = 0; cHigh = 100;
    end

    cmap = feval(cfgExp.plotting.colormap, 256);

    hFig = figure('Name', 'Figure 1: Attack Matrix Heatmap', 'Color', 'w', ...
        'Visible', 'off', 'Position', [80, 80, 1280, 520]);
    try hFig.Theme = 'light'; catch, end
    colormap(hFig, cmap);

    tl = tiledlayout(hFig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
    title(tl, sprintf('%s — Task Completion Rate Across Attack Strategies & Strengths', algoStr), ...
        'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0], 'Interpreter', 'none');
    subtitle(tl, sprintf('n = %d paired seeds per cell | Travel: 5 m/s | Deadlines: finite | Attack window: [%g, %g] s | Colormap: %s', ...
        cfgExp.attack.nReps, cfgExp.attack.timingWindowSec(1), cfgExp.attack.timingWindowSec(2), cfgExp.plotting.colormap), ...
        'FontSize', 10, 'Color', [0.20 0.20 0.20], 'Interpreter', 'none');

    for si = 1:numel(scenarios)
        sc    = scenarios{si};
        scDef = cfgExp.scenarios.(sc);
        slots = cfgExp.attack.realisedSlots.(sc);

        ax = nexttile(tl, si);
        M  = meanMats{si};
        S  = stdMats{si};
        imagesc(ax, M, [cLow, cHigh]);
        hold(ax, 'on');

        for xg = 0.5:1:(nC + 0.5)
            plot(ax, [xg xg], [0.5, nR + 0.5], 'Color', [1 1 1], 'LineWidth', 1.2);
        end
        for yg = 0.5:1:(nR + 0.5)
            plot(ax, [0.5, nC + 0.5], [yg yg], 'Color', [1 1 1], 'LineWidth', 1.2);
        end

        xLabels = cell(1, nC);
        for ci = 1:nC
            xLabels{ci} = sprintf('%.2f (%d/%d)', strengths(ci), slots(ci), scDef.totalSlots);
        end

        set(ax, 'XTick', 1:nC, 'XTickLabel', xLabels, ...
            'YTick', 1:nR, 'YTickLabel', stratLabels, ...
            'FontSize', 10.5, 'FontWeight', 'bold', 'TickLength', [0 0]);
        xlabel(ax, 'Interruption Strength (fraction & realised slots)', 'FontWeight', 'bold');
        if si == 1
            ylabel(ax, 'Attack Strategy', 'FontWeight', 'bold');
        end
        title(ax, sprintf('%s (%d UAVs, %d tasks)', scDef.label, scDef.nUAV, scDef.nTasks), ...
            'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);

        for ri = 1:nR
            for ci = 1:nC
                normVal = (M(ri, ci) - cLow) / max(1e-9, cHigh - cLow);
                cIdx = max(1, min(size(cmap, 1), round(normVal * (size(cmap, 1) - 1)) + 1));
                rgb  = cmap(cIdx, :);
                lum  = 0.2126 * rgb(1) + 0.7152 * rgb(2) + 0.0722 * rgb(3);
                if lum < 0.52
                    txtCol = [1 1 1];
                else
                    txtCol = [0 0 0];
                end
                text(ax, ci, ri, sprintf('%.2f%%\n± %.2f%%', M(ri, ci), S(ri, ci)), ...
                    'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
                    'FontSize', 10.5, 'FontWeight', 'bold', 'Color', txtCol);
            end
        end
        styleCleanAxes(ax);
    end

    cb = colorbar(ax);
    cb.Layout.Tile = 'east';
    cb.Color = [0 0 0];
    cb.Label.String = 'Completion Rate (%)';
    cb.Label.FontSize = 11;
    cb.Label.FontWeight = 'bold';
    cb.Label.Color = [0 0 0];

    files = saveFigurePng(hFig, outDir, 'fig1_attack_heatmap', cfgExp.plotting.dpi);
end

%% ======================= FIGURE 2: MC DISTRIBUTIONS =======================

function files = plotFig2MCDistributions(T, cfgExp, algoStr, outDir)
    metricName = cfgExp.metrics.primary;
    scenarios  = cfgExp.scenarios.names;

    valsCell = cell(1, numel(scenarios));
    allVals  = [];
    for si = 1:numel(scenarios)
        mask = strcmpi(T.scenario, scenarios{si});
        v = T.(metricName)(mask) * 100;
        valsCell{si} = v;
        allVals = [allVals; v(:)]; %#ok<AGROW>
    end

    xMin  = max(0, floor(min(allVals) - 2));
    xMax  = min(100, ceil(max(allVals) + 2));
    edges = linspace(xMin, xMax, 25);

    hFig = figure('Name', 'Figure 2: Monte Carlo Distributions', 'Color', 'w', ...
        'Visible', 'off', 'Position', [80, 80, 1240, 500]);
    try hFig.Theme = 'light'; catch, end
    tl = tiledlayout(hFig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
    title(tl, sprintf('%s — Monte Carlo Completion Rate Distributions (%s, I = %.2f)', ...
        algoStr, cfgExp.montecarlo.strategyLabel, cfgExp.montecarlo.strength), ...
        'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);

    colors   = {[0.18, 0.48, 0.72], [0.82, 0.36, 0.18]};
    maxY     = 0;
    axesList = gobjects(1, numel(scenarios));

    for si = 1:numel(scenarios)
        sc    = scenarios{si};
        scDef = cfgExp.scenarios.(sc);
        v  = valsCell{si};
        mu = mean(v);
        sd = std(v);
        n  = numel(v);

        ax = nexttile(tl, si);
        axesList(si) = ax;
        hold(ax, 'on');

        h = histogram(ax, v, edges, 'FaceColor', colors{si}, 'EdgeColor', 'w', 'FaceAlpha', 0.80, ...
            'DisplayName', sprintf('n = %d runs', n));
        yTop = max(h.Values) * 1.18;
        maxY = max(maxY, yTop);

        bandLo = max(xMin, mu - sd);
        bandHi = min(xMax, mu + sd);
        p = patch(ax, [bandLo, bandHi, bandHi, bandLo], [0, 0, yTop, yTop], colors{si}, ...
            'FaceAlpha', 0.14, 'EdgeColor', 'none', ...
            'DisplayName', sprintf('±1 SD (%.2f%%)', sd));
        uistack(p, 'bottom');

        xline(ax, mu, 'k--', 'LineWidth', 2.0, ...
            'DisplayName', sprintf('Mean = %.2f%%', mu));

        xlim(ax, [xMin, xMax]);
        xlabel(ax, 'Completion Rate (%)', 'FontWeight', 'bold');
        ylabel(ax, 'Run Count', 'FontWeight', 'bold');
        title(ax, sprintf('%s (%d/%d slots degraded)', scDef.label, ...
            cfgExp.montecarlo.realisedSlots.(sc), scDef.totalSlots), ...
            'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
        lg = legend(ax, 'Location', 'northwest', 'Box', 'on', 'FontSize', 9.5);
        lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.6 0.6 0.6];
        grid(ax, 'on');
        styleCleanAxes(ax);
    end

    for si = 1:numel(scenarios)
        ylim(axesList(si), [0, max(10, ceil(maxY))]);
        patches = findobj(axesList(si), 'Type', 'Patch');
        for pIdx = 1:numel(patches)
            yd = patches(pIdx).YData;
            yd(yd > 0) = max(10, ceil(maxY));
            patches(pIdx).YData = yd;
        end
    end

    files = saveFigurePng(hFig, outDir, 'fig2_mc_distributions', cfgExp.plotting.dpi);
end

%% ======================= FIGURE 3: MONTE CARLO METRICS SUMMARY =======================

function files = plotFig3MCMetrics(T, cfgExp, outDir, algoStr)
% Monte Carlo means +/- 95% CI: completion, completion over feasible tasks
% (V2/shared/metrics/classify_failures.m),
% deadline-miss rate, and the BDTR paper's R_task, R_time and CRI.
zVal      = cfgExp.plotting.mcSummary.zValue;
scenarios = cfgExp.scenarios.names;
nSc       = numel(scenarios);
nExpected = cfgExp.montecarlo.nRuns;

total = T.nCompleted + T.nImpossible + T.nDeadlineMiss + T.nUnfinished;
data  = [T.completionRate, T.completionRateFeasible, T.nDeadlineMiss ./ total];
labels = {'Completion rate', 'Completion over feasible tasks', 'Deadline-miss rate (lower is better)'};

means = zeros(3, nSc); cis = zeros(3, nSc);
resMetrics = {'R_task', 'R_time', 'CRI'};  % BDTR paper, Eqs. 5-7
resM = zeros(3, nSc); resCI = zeros(3, nSc);
for si = 1:nSc
    sc = scenarios{si};
    mask = strcmpi(T.scenario, sc) & strcmpi(T.strategy_code, cfgExp.montecarlo.strategyCode) & ...
           abs(T.strength - cfgExp.montecarlo.strength) < 1e-9;
    assert(sum(mask) == nExpected, 'Expected %d MC rows for %s, found %d.', nExpected, sc, sum(mask));
    for mi = 1:3
        v = 100 * data(mask, mi);
        means(mi, si) = mean(v);
        cis(mi, si) = zVal * std(v) / sqrt(numel(v));
        fprintf('  %s fig3 %-6s metric %d: %.2f +/- %.2f\n', algoStr, sc, mi, means(mi, si), cis(mi, si));
    end
    for mi = 1:3
        v = T.(resMetrics{mi})(mask);
        resM(mi, si) = mean(v);
        resCI(mi, si) = zVal * std(v) / sqrt(numel(v));
    end
end

hFig = figure('Name', [algoStr ' Figure 3: Monte Carlo Completion and Deadline Misses'], 'Color', 'w', ...
    'Visible', 'off', 'Position', [100, 100, 1450, 540]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 1, 5, 'Padding', 'compact', 'TileSpacing', 'compact');
colors = {[0.18, 0.48, 0.72], [0.82, 0.36, 0.18]};
offsets = [-0.19, 0.19];

ax = nexttile(tl, 1, [1, 3]);
hold(ax, 'on');
legendHandles = gobjects(1, nSc);
for si = 1:nSc
    scDef = cfgExp.scenarios.(scenarios{si});
    x = (1:3) + offsets(si);
    legendHandles(si) = bar(ax, x, means(:, si), 0.34, 'FaceColor', colors{si}, 'EdgeColor', 'none');
    errorbar(ax, x, means(:, si), cis(:, si), 'k', 'LineStyle', 'none', 'LineWidth', 1.3, 'CapSize', 8);
    for mi = 1:3
        text(ax, x(mi), means(mi, si) + cis(mi, si) + 2, sprintf('%.1f%%', means(mi, si)), ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
            'FontSize', 10, 'FontWeight', 'bold', 'Color', [0 0 0]);
    end
    legendHandles(si).DisplayName = scDef.label;
end
set(ax, 'XTick', 1:3, 'XTickLabel', labels, 'TickLabelInterpreter', 'none', 'FontSize', 10.5, 'FontWeight', 'bold');
xlim(ax, [0.5, 3.5]); ylim(ax, [0, 110]); yticks(ax, 0:20:100);
ylabel(ax, 'Share of tasks (%)', 'FontWeight', 'bold');
title(ax, 'Task outcomes', 'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
grid(ax, 'on'); ax.Layer = 'top'; styleCleanAxes(ax);

ax2 = nexttile(tl, 4, [1, 2]);
hold(ax2, 'on');
for si = 1:nSc
    x = (1:3) + offsets(si);
    bar(ax2, x, resM(:, si), 0.34, 'FaceColor', colors{si}, 'EdgeColor', 'none');
    errorbar(ax2, x, resM(:, si), resCI(:, si), 'k', 'LineStyle', 'none', 'LineWidth', 1.3, 'CapSize', 8);
    for mi = 1:3
        text(ax2, x(mi), resM(mi, si) + resCI(mi, si) + 0.02, sprintf('%.3f', resM(mi, si)), ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
            'FontSize', 10, 'FontWeight', 'bold', 'Color', [0 0 0]);
    end
end
set(ax2, 'XTick', 1:3, 'XTickLabel', {}, 'FontSize', 10.5, 'FontWeight', 'bold');
% Drawn as text because the exported CRI tick label came out garbled.
text(ax2, 1:3, -0.025 * ones(1, 3), {'R_{task}', 'R_{time}', 'CRI'}, 'HorizontalAlignment', 'center', ...
    'VerticalAlignment', 'top', 'FontSize', 10.5, 'FontWeight', 'bold', 'Color', [0 0 0]);
xlim(ax2, [0.5, 3.5]); ylim(ax2, [0, 1.1]); yticks(ax2, 0:0.2:1);
ylabel(ax2, 'Score (higher is better)', 'FontWeight', 'bold');
title(ax2, 'Resilience metrics (BDTR paper, Eqs. 5-7)', 'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
grid(ax2, 'on'); ax2.Layer = 'top'; styleCleanAxes(ax2);

title(tl, sprintf('%s — Monte Carlo Completion and Deadline Misses', algoStr), ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0], 'Interpreter', 'none');
subtitle(tl, sprintf('Mean ± 95%% CI over %d runs per scenario (%s, strength %.2f); completion: higher is better', ...
    nExpected, cfgExp.montecarlo.strategyLabel, cfgExp.montecarlo.strength), 'FontSize', 11, 'Interpreter', 'none');
lg = legend(ax, legendHandles, 'Orientation', 'horizontal', 'FontSize', 10.5, 'Box', 'on');
lg.Layout.Tile = 'south';
lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.6 0.6 0.6];

files = saveFigurePng(hFig, outDir, 'fig3_mc_metrics', cfgExp.plotting.dpi);
end

%% ======================= FIGURE 4: CRI VS ATTACK =======================

function files = plotFig4CriVsAttack(T, cfgExp, outDir, algoStr)
    scenarios   = cfgExp.scenarios.names;
    stratLabels = {cfgExp.strategies.label};
    stratCodes  = {cfgExp.strategies.code};
    strengths   = cfgExp.attack.strengths;
    nSc         = numel(scenarios);
    nSt         = numel(stratCodes);
    nC          = numel(strengths);
    nReps       = cfgExp.attack.nReps;
    tCrit       = 2.04523; % t-distribution, df = 29, two-sided 95% CI

    means = zeros(nSc, nSt, nC);
    cis   = zeros(nSc, nSt, nC);

    fprintf('\n--- Figure 4: CRI (Eq. 7) vs Payload Slots Lost (t = %.5f, df = %d, n = %d) ---\n', ...
        tCrit, nReps - 1, nReps);
    fprintf('  %-5s | %-8s | %-5s | %-8s | %-10s | %-10s\n', ...
        'Scen', 'Strategy', 'Slots', 'Strength', 'Mean CRI', '95% CI (+/-)');

    for si = 1:nSc
        sc    = scenarios{si};
        scDef = cfgExp.scenarios.(sc);
        slots = cfgExp.attack.realisedSlots.(sc);
        for ri = 1:nSt
            for ci = 1:nC
                mask = strcmpi(T.scenario, sc) & ...
                       strcmpi(T.strategy_code, stratCodes{ri}) & ...
                       abs(T.strength - strengths(ci)) < 1e-9;
                vals = T.CRI(mask);
                assert(numel(vals) == nReps, 'plot_results:missingAttackCell', ...
                    'Expected %d runs for %s/%s/%.2f, got %d.', ...
                    nReps, sc, stratCodes{ri}, strengths(ci), numel(vals));
                mu = mean(vals);
                sd = std(vals);
                hw = tCrit * sd / sqrt(nReps);
                means(si, ri, ci) = mu;
                cis(si, ri, ci)   = hw;
                fprintf('  %-5s | %-8s | %-5d | %-8.2f | %-10.6f | %-10.6f\n', ...
                    scDef.label, stratLabels{ri}, slots(ci), strengths(ci), mu, hw);
            end
            seq = squeeze(means(si, ri, :));
            if ~all(diff(seq) < 0)
                fprintf('  [NOTE] CRI does not fall at every step for %s / %s: [%s]\n', ...
                    scDef.label, stratLabels{ri}, num2str(seq', '%.4f '));
            end
        end
    end

    hFig = figure('Name', 'Figure 4: CRI vs Payload Slots Lost', 'Color', 'w', ...
        'Visible', 'off', 'Position', [80, 80, 1220, 560]);
    try hFig.Theme = 'light'; catch, end
    tl = tiledlayout(hFig, 1, nSc, 'Padding', 'compact', 'TileSpacing', 'compact');
    title(tl, sprintf('%s — Combined resilience index (CRI, Eq. 7) by payload slots lost (mean ± 95%% CI, 30 seeds)', algoStr), ...
        'FontSize', 13, 'FontWeight', 'bold', 'Color', [0 0 0], 'Interpreter', 'none');
    xlabel(tl, { ...
        'Attacks are drawn across the timing window [67.5, 270] s, not applied one after another in time.', ...
        '''Slots lost'' is the number of failed (UAV, payload) slots. CRI = 0.5 R_task + 0.5 R_time (BDTR paper, Eqs. 5-7).'}, ...
        'FontSize', 9, 'Color', [0.25 0.25 0.25], 'Interpreter', 'none');

    colors  = {[0.18, 0.48, 0.72], [0.18, 0.58, 0.42], [0.82, 0.36, 0.18]};
    markers = {'o', 's', '^'};
    dodges  = {[-0.08, 0, 0.08], [-0.16, 0, 0.16]};
    yLims = [floor(20 * min(means(:) - cis(:))) / 20, ceil(20 * max(means(:) + cis(:))) / 20 + 0.05];

    for si = 1:nSc
        sc    = scenarios{si};
        scDef = cfgExp.scenarios.(sc);
        slots = cfgExp.attack.realisedSlots.(sc);
        ax    = nexttile(tl, si);
        hold(ax, 'on');

        for ri = 1:nSt
            xVals = slots + dodges{si}(ri);
            yVals = squeeze(means(si, ri, :))';
            eVals = squeeze(cis(si, ri, :))';
            errorbar(ax, xVals, yVals, eVals, ['-' markers{ri}], ...
                'Color', colors{ri}, 'LineWidth', 1.8, ...
                'MarkerSize', 7.5, 'MarkerFaceColor', colors{ri}, ...
                'CapSize', 5, 'DisplayName', stratLabels{ri});
        end

        xTicks = slots;
        xTickLabels = cell(1, nC);
        for ci = 1:nC
            xTickLabels{ci} = sprintf('%d\\newline(%.2f)', slots(ci), strengths(ci));
        end
        set(ax, 'XTick', xTicks, 'XTickLabel', xTickLabels, ...
            'YTick', 0:0.05:1.5, 'FontSize', 10.5, 'FontWeight', 'bold');
        xlim(ax, [min(slots) - 0.65, max(slots) + 0.65]);
        ylim(ax, yLims);
        xlabel(ax, 'Payload slots lost (interruption strength)', 'FontWeight', 'bold');
        if si == 1
            ylabel(ax, 'CRI, Eq. 7 (higher is better)', 'FontWeight', 'bold');
        end
        title(ax, sprintf('%s (%d UAVs, %d tasks)', scDef.label, scDef.nUAV, scDef.nTasks), ...
            'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
        lg = legend(ax, 'Location', 'northeast', 'Box', 'on', 'FontSize', 9.5);
        lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.6 0.6 0.6];
        grid(ax, 'on');
        styleCleanAxes(ax);
    end

    files = saveFigurePng(hFig, outDir, 'fig4_cri_vs_attack', cfgExp.plotting.dpi);
end

%% ======================= HELPERS =======================

function styleCleanAxes(ax)
    ax.Color     = [1 1 1];
    ax.XColor    = [0 0 0];
    ax.YColor    = [0 0 0];
    ax.GridColor = [0.80 0.80 0.80];
    box(ax, 'on');
end

function files = saveFigurePng(hFig, outDir, baseName, dpi)
    pngPath = fullfile(outDir, [baseName, '.png']);
    exportgraphics(hFig, pngPath, 'Resolution', dpi);
    close(hFig);
    files = {pngPath};
end
