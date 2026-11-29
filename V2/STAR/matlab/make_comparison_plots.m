function make_comparison_plots()
% MAKE_COMPARISON_PLOTS  Generate 2 comparison figures (300 DPI PNG + FIG)
%   comparing BDTR vs. STAR in V2/comparison_plots/.
%   Reads only from precomputed CSVs (BDTR/results, STAR/results).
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
TsA = readtable(fullfile(rootDir, 'STAR', 'results', 'attack', 'star_full_attack_runs.csv'), 'TextType', 'string');
TsM = readtable(fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_full_mc_runs.csv'), 'TextType', 'string');

colBdtr = [0.80, 0.32, 0.16];  % Burnt orange
colStar = [0.08, 0.42, 0.70];  % Deep blue

files = {};
files = [files, makeComp1CompletionRate(TbM, TsM, cfgExp, colBdtr, colStar, outDir)];
files = [files, makeComp2AttackTrends(TbA, TsA, cfgExp, colBdtr, colStar, outDir)];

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
        criB = zeros(1, 3); criS = zeros(1, 3);

        for ci = 1:3
            mask = strcmpi(TsA.scenario, sc) & strcmpi(TsA.strategy_code, stratCodes{ri}) & ...
                   abs(TsA.strength - strengths(ci)) < 1e-9;
            vB = TbA.completionRate(mask) * 100;
            vS = TsA.completionRate(mask) * 100;
            mB(ci) = mean(vB); eB(ci) = tCrit * std(vB) / sqrt(nReps);
            mS(ci) = mean(vS); eS(ci) = tCrit * std(vS) / sqrt(nReps);
            criB(ci) = mean(TbA.CRI(mask));
            criS(ci) = mean(TsA.CRI(mask));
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
