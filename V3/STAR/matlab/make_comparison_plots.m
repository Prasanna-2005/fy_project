function make_comparison_plots()
% MAKE_COMPARISON_PLOTS  Generate 5 comparison figures (300 DPI PNG + FIG)
%   comparing BDTR vs. STAR in V2/comparison_plots/.
%   Reads only from precomputed CSVs (BDTR/results, STAR/results).
%   Impossible tasks use the shared data-only definition in V2/shared/metrics/classify_failures.m.
%
%   "Impossible" is an optimistic (generous) bound: it asks whether any drone carrying the
%   required payload could finish the task if it had nothing else to do, flying straight from
%   its t=0 position and ignoring queues and other tasks. Only clearly hopeless tasks are
%   excluded, so the feasible denominator is as large as possible. Feasible completion
%   therefore means completion over tasks that were not provably impossible, not completion
%   over truly achievable tasks. This definition is identical for both algorithms, and raw
%   completion remains the headline metric.
%   Uses strictly "BDTR" and "STAR" labels everywhere.

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
addpath(fullfile(rootDir, 'shared', 'config'));
cfgExp = experiment_config();

outDir = fullfile(rootDir, 'comparison_plots');
if ~exist(outDir, 'dir')
    mkdir(outDir);
end

TbA = readtable(fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv'), 'TextType', 'string');
TbM = readtable(fullfile(rootDir, 'BDTR', 'results', 'montecarlo', 'bdtr_mc_runs.csv'), 'TextType', 'string');
TsA = readtable(fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv'), 'TextType', 'string');
TsM = readtable(fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_realloc_mc_runs.csv'), 'TextType', 'string');

colBdtr = [0.80, 0.32, 0.16];  % Burnt orange
colStar = [0.08, 0.42, 0.70];  % Deep blue

files = {};
files = [files, makeComp1CompletionRate(TbM, TsM, cfgExp, colBdtr, colStar, outDir)];
files = [files, makeComp2AttackTrends(TbA, TsA, cfgExp, colBdtr, colStar, outDir)];
files = [files, makeComp3FeasibleCompletion(TbA, TsA, TbM, TsM, cfgExp, colBdtr, colStar, outDir)];
files = [files, makeComp4FailureCauses(TbA, TsA, TbM, TsM, cfgExp, outDir)];
files = [files, makeComp5Resilience(TbA, TsA, TbM, TsM, cfgExp, colBdtr, colStar, outDir)];

fprintf('\n====================================================================================\n');
fprintf('  MAKE_COMPARISON_PLOTS COMPLETE (%d files written to %s)\n', numel(files), outDir);
fprintf('====================================================================================\n');
for i = 1:numel(files)
    fprintf('  - %s\n', files{i});
end
fprintf('\n');
end

%% ================= COMP 1: COMPLETION RATE (BDTR vs STAR) =================
function files = makeComp1CompletionRate(TbM, TsM, cfgExp, colBdtr, colStar, outDir)
rng(20261129, 'twister');
scenarios = cfgExp.scenarios.names;
zVal = cfgExp.plotting.mcSummary.zValue;

hFig = figure('Name', 'Comparison 1: Completion Rate (BDTR vs STAR)', 'Color', 'w', ...
    'Visible', 'off', 'Position', [80, 80, 1180, 520]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, 'Completion Rate Comparison: BDTR vs. STAR (Monte Carlo, n = 300, Random @ 0.55)', ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);

% Left panel: Monte Carlo Distributions (box + jitter + mean diamond)
ax1 = nexttile(tl, 1);
hold(ax1, 'on');
for si = 1:numel(scenarios)
    sc = scenarios{si};
    vB = TbM.completionRate(strcmpi(TbM.scenario, sc)) * 100;
    vS = TsM.completionRate(strcmpi(TsM.scenario, sc)) * 100;
    drawBoxWithJitter(ax1, si - 0.18, vB, 0.26, colBdtr);
    drawBoxWithJitter(ax1, si + 0.18, vS, 0.26, colStar);
    text(ax1, si, max(max(vB), max(vS)) + 1.8, sprintf('+%.2f pp', mean(vS) - mean(vB)), ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
        'FontSize', 10, 'FontWeight', 'bold', 'Color', colStar);
end
xline(ax1, 1.5, ':', 'Color', [0.80 0.80 0.80], 'LineWidth', 1.1, 'HandleVisibility', 'off');
hB = patch(ax1, NaN, NaN, colBdtr, 'FaceAlpha', 0.45, 'EdgeColor', colBdtr, 'LineWidth', 1.4);
hS = patch(ax1, NaN, NaN, colStar, 'FaceAlpha', 0.45, 'EdgeColor', colStar, 'LineWidth', 1.4);
set(ax1, 'XTick', [1, 2], 'XTickLabel', {'Small\newline(5 UAVs, 80 tasks)', 'Large\newline(10 UAVs, 120 tasks)'}, ...
    'FontSize', 10.5, 'FontWeight', 'bold');
xlim(ax1, [0.45, 2.55]);
ylim(ax1, [38, 102]);
ylabel(ax1, 'Completion Rate (%)', 'FontWeight', 'bold');
title(ax1, 'Per-Run Distribution (n = 300 paired seeds)', 'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
lg1 = legend(ax1, [hB, hS], {'BDTR', 'STAR'}, 'Location', 'southwest', 'Box', 'on', 'FontSize', 10);
lg1.Color = [1 1 1]; lg1.TextColor = [0 0 0]; lg1.EdgeColor = [0.65 0.65 0.65];
grid(ax1, 'on');
styleCleanAxes(ax1);

% Right panel: Grouped Mean +- 95% CI Bars with exact mean labels
ax2 = nexttile(tl, 2);
hold(ax2, 'on');
mB = zeros(1, 2); ciB = zeros(1, 2);
mS = zeros(1, 2); ciS = zeros(1, 2);
for si = 1:2
    sc = scenarios{si};
    vB = TbM.completionRate(strcmpi(TbM.scenario, sc)) * 100;
    vS = TsM.completionRate(strcmpi(TsM.scenario, sc)) * 100;
    mB(si) = mean(vB); ciB(si) = zVal * std(vB) / sqrt(numel(vB));
    mS(si) = mean(vS); ciS(si) = zVal * std(vS) / sqrt(numel(vS));
end

x = [1, 2];
bB = bar(ax2, x - 0.17, mB, 0.32, 'FaceColor', colBdtr, 'EdgeColor', 'none', 'DisplayName', 'BDTR');
bS = bar(ax2, x + 0.17, mS, 0.32, 'FaceColor', colStar, 'EdgeColor', 'none', 'DisplayName', 'STAR');
errorbar(ax2, x - 0.17, mB, ciB, '.', 'Color', [0 0 0], 'LineWidth', 1.6, 'CapSize', 5, 'HandleVisibility', 'off');
errorbar(ax2, x + 0.17, mS, ciS, '.', 'Color', [0 0 0], 'LineWidth', 1.6, 'CapSize', 5, 'HandleVisibility', 'off');

for si = 1:2
    text(ax2, x(si) - 0.17, mB(si) + ciB(si) + 1.2, sprintf('%.2f%%', mB(si)), ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', 'FontSize', 10, 'FontWeight', 'bold', 'Color', colBdtr);
    text(ax2, x(si) + 0.17, mS(si) + ciS(si) + 1.2, sprintf('%.2f%%', mS(si)), ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', 'FontSize', 10, 'FontWeight', 'bold', 'Color', colStar);
end

set(ax2, 'XTick', [1, 2], 'XTickLabel', {'Small\newline(4/8 slots lost)', 'Large\newline(10/19 slots lost)'}, ...
    'FontSize', 10.5, 'FontWeight', 'bold');
xlim(ax2, [0.45, 2.55]);
ylim(ax2, [0, 96]);
ylabel(ax2, 'Mean Completion Rate (%)', 'FontWeight', 'bold');
title(ax2, 'Mean ± 95% CI Summary', 'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
lg2 = legend(ax2, [bB, bS], {'BDTR', 'STAR'}, 'Location', 'northwest', 'Box', 'on', 'FontSize', 10);
lg2.Color = [1 1 1]; lg2.TextColor = [0 0 0]; lg2.EdgeColor = [0.65 0.65 0.65];
grid(ax2, 'on');
styleCleanAxes(ax2);

files = saveFigureBoth(hFig, outDir, 'comp1_completion_rate', 300);
end

%% ================= COMP 2: ATTACK TRENDS (2x3 GRID, 2 LINES) =================
function files = makeComp2AttackTrends(TbA, TsA, cfgExp, colBdtr, colStar, outDir)
scenarios   = cfgExp.scenarios.names;
stratCodes  = {cfgExp.strategies.code};
stratLabels = {cfgExp.strategies.label};
strengths   = cfgExp.attack.strengths;
nReps       = cfgExp.attack.nReps;
tCrit       = 2.04523;

hFig = figure('Name', 'Comparison 2: Attack Trends (BDTR vs STAR)', 'Color', 'w', ...
    'Visible', 'off', 'Position', [50, 50, 1340, 760]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 2, 3, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, 'Attack Robustness: BDTR vs. STAR Across Strategies & Strengths (Mean ± 95% CI, n = 30)', ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);

hLegendPair = gobjects(1, 2);

for si = 1:numel(scenarios)
    sc    = scenarios{si};
    scDef = cfgExp.scenarios.(sc);
    slots = cfgExp.attack.realisedSlots.(sc);

    for ri = 1:numel(stratCodes)
        ax = nexttile(tl, (si - 1) * 3 + ri);
        hold(ax, 'on');

        mB = zeros(1, 3); eB = zeros(1, 3);
        mS = zeros(1, 3); eS = zeros(1, 3);

        for ci = 1:3
            mask = strcmpi(TsA.scenario, sc) & strcmpi(TsA.strategy_code, stratCodes{ri}) & ...
                   abs(TsA.strength - strengths(ci)) < 1e-9;
            vB = TbA.completionRate(mask) * 100;
            vS = TsA.completionRate(mask) * 100;
            mB(ci) = mean(vB); eB(ci) = tCrit * std(vB) / sqrt(nReps);
            mS(ci) = mean(vS); eS(ci) = tCrit * std(vS) / sqrt(nReps);
        end

        hB = errorbar(ax, strengths, mB, eB, '--o', 'Color', colBdtr, 'LineWidth', 1.9, ...
            'MarkerSize', 7, 'MarkerFaceColor', [1 1 1], 'CapSize', 5, 'DisplayName', 'BDTR');
        hS = errorbar(ax, strengths, mS, eS, '-s', 'Color', colStar, 'LineWidth', 2.2, ...
            'MarkerSize', 7.5, 'MarkerFaceColor', colStar, 'CapSize', 5, 'DisplayName', 'STAR');

        if si == 1 && ri == 1
            hLegendPair = [hB, hS];
        end

        % Annotate gap cleanly above STAR points
        for ci = 1:3
            text(ax, strengths(ci), mS(ci) + eS(ci) + 1.3, sprintf('+%.1f pp', mS(ci) - mB(ci)), ...
                'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
                'FontSize', 8.5, 'FontWeight', 'bold', 'Color', colStar);
        end

        xTickLabels = cell(1, 3);
        for ci = 1:3
            xTickLabels{ci} = sprintf('%.2f (%d/%d)', strengths(ci), slots(ci), scDef.totalSlots);
        end
        set(ax, 'XTick', strengths, 'XTickLabel', xTickLabels, 'FontSize', 9.5, 'FontWeight', 'bold');
        xlim(ax, [0.35, 0.75]);
        ylim(ax, [42, 95]);

        if ri == 1
            ylabel(ax, sprintf('%s\nCompletion Rate (%%)', scDef.label), 'FontWeight', 'bold');
        end
        if si == 1
            title(ax, sprintf('%s Attack', stratLabels{ri}), 'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
        else
            xlabel(ax, 'Interruption Strength (slots lost)', 'FontWeight', 'bold');
        end
        grid(ax, 'on');
        styleCleanAxes(ax);
    end
end

lg = legend(hLegendPair, {'BDTR', 'STAR'}, 'Orientation', 'horizontal', ...
    'FontSize', 11, 'FontWeight', 'bold', 'Box', 'on');
lg.Layout.Tile = 'north';
lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.65 0.65 0.65];

files = saveFigureBoth(hFig, outDir, 'comp2_attack_trends', 300);
end

%% ================= COMP 3: FEASIBLE COMPLETION (BDTR vs STAR) =================
function files = makeComp3FeasibleCompletion(TbA, TsA, TbM, TsM, cfgExp, colBdtr, colStar, outDir)
% Impossible tasks: V2/shared/metrics/classify_failures.m (same for both algorithms).
% Markers: mean completion over feasible tasks, completed / (total - impossible),
% with 95% CI. Faint bars: mean completion over all tasks. The connecting line
% is the gap between the two.
scenarios   = cfgExp.scenarios.names;
stratCodes  = {cfgExp.strategies.code};
stratLabels = {cfgExp.strategies.label};
strengths   = cfgExp.attack.strengths;
algCols     = [colBdtr; colStar];
markers     = {'o', 's'};

hFig = figure('Name', 'Comparison 3: Feasible Completion (BDTR vs STAR)', 'Color', 'w', ...
    'Visible', 'off', 'Position', [40, 40, 1450, 850]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 2, 1, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, 'Completion over Feasible Tasks: BDTR vs. STAR', ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);
subtitle(tl, 'Markers: feasible tasks (mean ± 95% CI). Faint bars: all tasks. Vertical line: gap between the two.', ...
    'FontSize', 11, 'Interpreter', 'none');

hLeg = gobjects(1, 4);
for si = 1:numel(scenarios)
    sc = scenarios{si};
    scDef = cfgExp.scenarios.(sc);
    ax = nexttile(tl, si);
    hold(ax, 'on');

    groups = {};
    x = 0; xt = []; labels = {};
    for ri = 1:numel(stratCodes)
        for ci = 1:numel(strengths)
            x = x + 1;
            mB = strcmpi(TbA.scenario, sc) & strcmpi(TbA.strategy_code, stratCodes{ri}) & abs(TbA.strength - strengths(ci)) < 1e-9;
            mS = strcmpi(TsA.scenario, sc) & strcmpi(TsA.strategy_code, stratCodes{ri}) & abs(TsA.strength - strengths(ci)) < 1e-9;
            groups{end+1} = {TbA(mB, :), TsA(mS, :)}; %#ok<AGROW>
            xt(end+1) = x; %#ok<AGROW>
            labels{end+1} = sprintf('%s %.2f', stratLabels{ri}, strengths(ci)); %#ok<AGROW>
        end
        x = x + 0.35;
    end
    x = x + 1.25;
    groups{end+1} = {TbM(strcmpi(TbM.scenario, sc), :), TsM(strcmpi(TsM.scenario, sc), :)}; %#ok<AGROW>
    xt(end+1) = x; %#ok<AGROW>
    labels{end+1} = sprintf('MC %s %.2f', cfgExp.montecarlo.strategyLabel, cfgExp.montecarlo.strength); %#ok<AGROW>
    xline(ax, (xt(end-1) + x) / 2, ':', 'Color', [0.4 0.4 0.4], 'LineWidth', 1.2, 'HandleVisibility', 'off');

    for g = 1:numel(groups)
        for k = 1:2
            T = groups{g}{k};
            assert(height(T) > 0, 'No rows for feasible completion plot.');
            xx = xt(g) + (k - 1.5) * 0.40;
            muA = 100 * mean(T.completionRate);
            feaV = 100 * T.completionRateFeasible;
            muF = mean(feaV, 'omitnan');
            ciF = 1.95996 * std(feaV, 'omitnan') / sqrt(sum(~isnan(feaV)));
            hb = patch(ax, [xx-0.17 xx+0.17 xx+0.17 xx-0.17], [0 0 muA muA], 1 - 0.35 * (1 - algCols(k, :)), 'EdgeColor', 'none');
            plot(ax, [xx, xx], [muA, muF], '-', 'Color', algCols(k, :), 'LineWidth', 1.6);
            errorbar(ax, xx, muF, ciF, 'Color', algCols(k, :), 'LineStyle', 'none', 'LineWidth', 1.1, 'CapSize', 6);
            hm = plot(ax, xx, muF, markers{k}, 'MarkerSize', 7.5, 'MarkerFaceColor', algCols(k, :), ...
                'MarkerEdgeColor', [1 1 1], 'LineWidth', 0.8);
            text(ax, xx, muF + ciF + 1.5, sprintf('%.1f', muF), 'HorizontalAlignment', 'center', ...
                'VerticalAlignment', 'bottom', 'FontSize', 8, 'FontWeight', 'bold', 'Color', 0.8 * algCols(k, :));
            text(ax, xx, muA - 3, sprintf('%.1f', muA), 'HorizontalAlignment', 'center', ...
                'VerticalAlignment', 'top', 'FontSize', 8, 'Color', [0.15 0.15 0.15]);
            if si == 1 && g == 1
                hLeg(k) = hm;
                hLeg(k + 2) = hb;
            end
        end
    end
    set(ax, 'XTick', xt, 'XTickLabel', labels, 'XTickLabelRotation', 0, 'FontSize', 9, 'FontWeight', 'bold');
    xlim(ax, [0.4, xt(end) + 0.6]); ylim(ax, [0, 110]); yticks(ax, 0:20:100);
    ylabel(ax, sprintf('%s\nCompletion (%%)', scDef.label), 'FontWeight', 'bold');
    title(ax, sprintf('%s (%d UAVs, %d tasks)', scDef.label, scDef.nUAV, scDef.nTasks), ...
        'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
    grid(ax, 'on'); ax.Layer = 'top';
    styleCleanAxes(ax);
end

lg = legend(hLeg, {'BDTR - feasible tasks', 'STAR - feasible tasks', 'BDTR - all tasks', 'STAR - all tasks'}, ...
    'Orientation', 'horizontal', 'FontSize', 11, 'FontWeight', 'bold', 'Box', 'on');
lg.Layout.Tile = 'south';
lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.65 0.65 0.65];
xlabel(tl, sprintf('Attack cells: n = %d seeds; Monte Carlo: n = %d seeds.', ...
    cfgExp.attack.nReps, cfgExp.montecarlo.nRuns), 'FontSize', 9.5);

files = saveFigureBoth(hFig, outDir, 'comp3_feasible_completion', 300);
end

%% ======================= SHARED HELPERS =======================
function drawBoxWithJitter(ax, xCenter, vals, width, col)
vals = sort(vals(:));
q25 = calcPrctile(vals, 25); q50 = calcPrctile(vals, 50); q75 = calcPrctile(vals, 75);
iqrVal = q75 - q25;
wLo = max(vals(1), q25 - 1.5 * iqrVal);
wHi = min(vals(end), q75 + 1.5 * iqrVal);
hw  = width / 2;

jx = xCenter + (rand(numel(vals), 1) - 0.5) * width * 0.55;
scatter(ax, jx, vals, 8, col, 'filled', 'MarkerFaceAlpha', 0.18, 'HandleVisibility', 'off');
plot(ax, [xCenter, xCenter], [wLo, q25], '-', 'Color', col, 'LineWidth', 1.3, 'HandleVisibility', 'off');
plot(ax, [xCenter, xCenter], [q75, wHi], '-', 'Color', col, 'LineWidth', 1.3, 'HandleVisibility', 'off');
plot(ax, [xCenter - hw*0.5, xCenter + hw*0.5], [wLo, wLo], '-', 'Color', col, 'LineWidth', 1.3, 'HandleVisibility', 'off');
plot(ax, [xCenter - hw*0.5, xCenter + hw*0.5], [wHi, wHi], '-', 'Color', col, 'LineWidth', 1.3, 'HandleVisibility', 'off');
patch(ax, [xCenter - hw, xCenter + hw, xCenter + hw, xCenter - hw], ...
    [q25, q25, q75, q75], col, 'FaceAlpha', 0.42, 'EdgeColor', col, 'LineWidth', 1.5, 'HandleVisibility', 'off');
plot(ax, [xCenter - hw, xCenter + hw], [q50, q50], '-', 'Color', [0 0 0], 'LineWidth', 2.0, 'HandleVisibility', 'off');
plot(ax, xCenter, mean(vals), 'd', 'MarkerSize', 6, 'MarkerFaceColor', [1 1 1], ...
    'MarkerEdgeColor', [0 0 0], 'LineWidth', 1.2, 'HandleVisibility', 'off');
end

function val = calcPrctile(x, pct)
xs = sort(x(:)); n = numel(xs);
if n == 0; val = NaN; elseif n == 1; val = xs(1);
else
    pos = (pct / 100) * n + 0.5;
    if pos <= 1; val = xs(1); elseif pos >= n; val = xs(n);
    else; lo = floor(pos); hi = ceil(pos); val = xs(lo) + (pos - lo) * (xs(hi) - xs(lo)); end
end
end

function styleCleanAxes(ax)
ax.Color = [1 1 1]; ax.XColor = [0 0 0]; ax.YColor = [0 0 0]; ax.GridColor = [0.82 0.82 0.82];
box(ax, 'on');
end

function files = saveFigureBoth(hFig, outDir, baseName, dpi)
pngPath = fullfile(outDir, [baseName, '.png']);
figPath = fullfile(outDir, [baseName, '.fig']);
exportgraphics(hFig, pngPath, 'Resolution', dpi);
savefig(hFig, figPath);
close(hFig);
files = {pngPath, figPath};
end

%% ================= COMP 4: FAILURE CAUSES (BDTR vs STAR) =================
function files = makeComp4FailureCauses(TbA, TsA, TbM, TsM, cfgExp, outDir)
% Grouped stacked bars: BDTR next to STAR. Stacks are the mean share of
% tasks (%) that were completed, impossible, deadline misses, or unfinished
% at the horizon (V2/shared/metrics/classify_failures.m). One panel per scenario for the
% attack experiment (strategy x strength) and one for Monte Carlo.
scenarios   = cfgExp.scenarios.names;
stratCodes  = {cfgExp.strategies.code};
stratLabels = {cfgExp.strategies.label};
strengths   = cfgExp.attack.strengths;
cols = [0.30 0.65 0.35;   % completed
        0.55 0.55 0.58;   % impossible
        0.85 0.33 0.25;   % deadline miss
        0.95 0.75 0.25];  % unfinished
names = {'Completed', 'Impossible', 'Deadline miss', 'Unfinished at horizon'};

hFig = figure('Name', 'Comparison 4: Failure Causes (BDTR vs STAR)', 'Color', 'w', ...
    'Visible', 'off', 'Position', [40, 40, 1500, 820]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 2, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, 'Task Outcomes: BDTR vs. STAR (mean % of tasks; left bar BDTR, right bar STAR)', ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);

hLeg = gobjects(1, 4);
for si = 1:numel(scenarios)
    sc = scenarios{si};
    scDef = cfgExp.scenarios.(sc);
    % attack panel
    ax = nexttile(tl, si);
    hold(ax, 'on');
    labels = {};
    x = 0;
    xt = [];
    for ri = 1:numel(stratCodes)
        for ci = 1:numel(strengths)
            x = x + 1;
            mB = strcmpi(TbA.scenario, sc) & strcmpi(TbA.strategy_code, stratCodes{ri}) & abs(TbA.strength - strengths(ci)) < 1e-9;
            mS = strcmpi(TsA.scenario, sc) & strcmpi(TsA.strategy_code, stratCodes{ri}) & abs(TsA.strength - strengths(ci)) < 1e-9;
            h = drawPair(ax, x, shareOf(TbA(mB, :)), shareOf(TsA(mS, :)), cols);
            if si == 1 && ri == 1 && ci == 1; hLeg = h; end
            xt(end+1) = x; %#ok<AGROW>
            labels{end+1} = sprintf('%s %.2f', stratLabels{ri}, strengths(ci)); %#ok<AGROW>
        end
        x = x + 0.6;
    end
    set(ax, 'XTick', xt, 'XTickLabel', labels, 'XTickLabelRotation', 35, 'FontSize', 8.5, 'FontWeight', 'bold');
    xlim(ax, [0.3, x + 0.1]); ylim(ax, [0, 100]);
    ylabel(ax, sprintf('%s\nShare of tasks (%%)', scDef.label), 'FontWeight', 'bold');
    title(ax, sprintf('%s - Attack experiment (n = %d seeds per cell)', scDef.label, cfgExp.attack.nReps), 'FontSize', 11.5, 'FontWeight', 'bold');
    grid(ax, 'on'); styleCleanAxes(ax);

    % MC panel
    ax = nexttile(tl, 2 + si);
    hold(ax, 'on');
    mB = strcmpi(TbM.scenario, sc);
    mS = strcmpi(TsM.scenario, sc);
    drawPair(ax, 1, shareOf(TbM(mB, :)), shareOf(TsM(mS, :)), cols);
    set(ax, 'XTick', 1, 'XTickLabel', {sprintf('%s %.2f', cfgExp.montecarlo.strategyLabel, cfgExp.montecarlo.strength)}, 'FontSize', 9.5, 'FontWeight', 'bold');
    xlim(ax, [0.3, 1.7]); ylim(ax, [0, 100]);
    ylabel(ax, sprintf('%s\nShare of tasks (%%)', scDef.label), 'FontWeight', 'bold');
    title(ax, sprintf('%s - Monte Carlo (n = %d seeds)', scDef.label, cfgExp.montecarlo.nRuns), 'FontSize', 11.5, 'FontWeight', 'bold');
    grid(ax, 'on'); styleCleanAxes(ax);
end

lg = legend(hLeg, names, 'Orientation', 'horizontal', 'FontSize', 11, 'FontWeight', 'bold', 'Box', 'on');
lg.Layout.Tile = 'north';
lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.65 0.65 0.65];
files = saveFigureBoth(hFig, outDir, 'comp4_failure_causes', 300);
end

function s = shareOf(T)
tot = T.nCompleted + T.nImpossible + T.nDeadlineMiss + T.nUnfinished;
s = 100 * [mean(T.nCompleted ./ tot), mean(T.nImpossible ./ tot), mean(T.nDeadlineMiss ./ tot), mean(T.nUnfinished ./ tot)];
end

function h = drawPair(ax, x, sB, sS, cols)
w = 0.36;
hB = bar(ax, x - w/2 - 0.02, sB, w, 'stacked', 'EdgeColor', [1 1 1]);
hS = bar(ax, x + w/2 + 0.02, sS, w, 'stacked', 'EdgeColor', [0.1 0.1 0.1], 'LineWidth', 0.8);
h = gobjects(1, 4);
for k = 1:4
    hB(k).FaceColor = cols(k, :);
    hS(k).FaceColor = cols(k, :);
    hB(k).HandleVisibility = 'off';
    h(k) = hS(k);
end
text(ax, x - w/2 - 0.02, 101.5, 'B', 'HorizontalAlignment', 'center', 'FontSize', 8, 'FontWeight', 'bold', 'Clipping', 'off');
text(ax, x + w/2 + 0.02, 101.5, 'S', 'HorizontalAlignment', 'center', 'FontSize', 8, 'FontWeight', 'bold', 'Clipping', 'off');
base = 0;
for k = 1:3
    if sB(k) >= 4
        text(ax, x - w/2 - 0.02, base + sB(k)/2, sprintf('%.0f', sB(k)), 'HorizontalAlignment', 'center', 'FontSize', 7, 'Color', [1 1 1], 'FontWeight', 'bold');
    end
    if sS(k) >= 4
        text(ax, x + w/2 + 0.02, base + sS(k)/2, sprintf('%.0f', sS(k)), 'HorizontalAlignment', 'center', 'FontSize', 7, 'Color', [1 1 1], 'FontWeight', 'bold');
    end
    base = base + sB(k);
end
end

%% ================= COMP 5: RESILIENCE METRICS (BDTR PAPER, EQS. 5-7) =================
function files = makeComp5Resilience(TbA, TsA, TbM, TsM, cfgExp, colBdtr, colStar, outDir)
% Means with 95% CI. Attack runs are first averaged over the 9 cases of each seed.
scenarios = cfgExp.scenarios.names;
metrics = {'R_task', 'R_time', 'CRI'};
labels = {'R_{task} (Eq. 5)', 'R_{time} (Eq. 6)', 'CRI (Eq. 7)'};
T_CRIT_DF29 = 2.04523;
sets = {TbM, TsM, cfgExp.plotting.mcSummary.zValue; TbA, TsA, T_CRIT_DF29};
xBase = [1, 2, 3, 4.6, 5.6, 6.6];
cols = {colBdtr, colStar};

hFig = figure('Name', 'Comparison 5: Resilience Metrics (BDTR vs STAR)', 'Color', 'w', ...
    'Visible', 'off', 'Position', [60, 60, 1320, 540]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, 'Resilience Metrics from the BDTR Paper: BDTR vs. STAR (mean ± 95% CI)', ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);
hLeg = gobjects(1, 2);
for si = 1:numel(scenarios)
    sc = scenarios{si};
    ax = nexttile(tl, si);
    hold(ax, 'on');
    for e = 1:2
        for k = 1:2
            T = sets{e, k};
            T = T(strcmpi(T.scenario, sc), :);
            for mi = 1:3
                v = splitapply(@mean, T.(metrics{mi}), findgroups(T.seed));
                x = xBase(3 * (e - 1) + mi) + (k - 1.5) * 0.40;
                ci = sets{e, 3} * std(v) / sqrt(numel(v));
                hb = bar(ax, x, mean(v), 0.38, 'FaceColor', cols{k}, 'EdgeColor', 'none');
                errorbar(ax, x, mean(v), ci, 'k', 'LineStyle', 'none', 'LineWidth', 1.1, 'CapSize', 5);
                text(ax, x, mean(v) + ci + 0.012, sprintf('%.3f', mean(v)), 'HorizontalAlignment', 'center', ...
                    'VerticalAlignment', 'bottom', 'FontSize', 8.5, 'FontWeight', 'bold', 'Color', 0.8 * cols{k});
                hLeg(k) = hb;
            end
        end
    end
    xline(ax, 3.8, ':', 'Color', [0.4 0.4 0.4], 'LineWidth', 1.2);
    text(ax, 2, 1.12, 'Monte Carlo (300 seeds)', 'HorizontalAlignment', 'center', 'FontSize', 10.5, 'FontWeight', 'bold');
    text(ax, 5.6, 1.12, 'Attack (30 seeds, 9 cases)', 'HorizontalAlignment', 'center', 'FontSize', 10.5, 'FontWeight', 'bold');
    set(ax, 'XTick', xBase, 'XTickLabel', [labels, labels], 'FontSize', 9.5, 'FontWeight', 'bold');
    xlim(ax, [0.4, 7.2]); ylim(ax, [0, 1.18]); yticks(ax, 0:0.2:1);
    ylabel(ax, 'Score (higher is better)', 'FontWeight', 'bold');
    title(ax, cfgExp.scenarios.(sc).label, 'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
    grid(ax, 'on'); ax.Layer = 'top';
    styleCleanAxes(ax);
end
lg = legend(hLeg, {'BDTR', 'STAR'}, 'Orientation', 'horizontal', 'FontSize', 11, 'FontWeight', 'bold', 'Box', 'on');
lg.Layout.Tile = 'south';
lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.65 0.65 0.65];
files = saveFigureBoth(hFig, outDir, 'comp5_resilience_metrics', 300);
end
