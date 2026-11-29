function make_star_plots(mode)
% MAKE_STAR_PLOTS  Generate STAR's own individual experiment plots in V2/STAR/plots/.
%   Mirrors V2/BDTR/plots/ (fig1..fig4) plus fig_star_ablations.png.
%   Uses only the label "STAR" everywhere (no BDTR comparisons inside V2/STAR/plots/).
%   Optional mode: 'all' (default) or 'heatmaps' (regenerates mean-only fig1_attack_heatmap.png
%   for both STAR and BDTR without altering V2/shared/ or other existing plots).

if nargin < 1 || isempty(mode)
    mode = 'all';
end

starDir = fileparts(mfilename('fullpath'));
rootDir = fileparts(fileparts(starDir));
addpath(fullfile(rootDir, 'shared', 'config'));
cfgExp = experiment_config();

outPlotDir = fullfile(rootDir, 'STAR', 'plots');
if ~exist(outPlotDir, 'dir')
    mkdir(outPlotDir);
end

atkTable = readtable(fullfile(rootDir, 'STAR', 'results', 'attack', 'star_full_attack_runs.csv'), 'TextType', 'string');

if strcmpi(mode, 'heatmaps')
    bdtrAtk = readtable(fullfile(rootDir, 'BDTR', 'results', 'attack', 'bdtr_attack_runs.csv'), 'TextType', 'string');
    bdtrPlotDir = fullfile(rootDir, 'BDTR', 'plots');
    f1 = plotFig1AttackHeatmap(bdtrAtk, cfgExp, 'BDTR', bdtrPlotDir);
    f2 = plotFig1AttackHeatmap(atkTable, cfgExp, 'STAR', outPlotDir);
    writtenFiles = [f1, f2];
    fprintf('  Updated heatmaps: %s, %s\n', writtenFiles{1}, writtenFiles{2});
    return;
end

mcTable  = readtable(fullfile(rootDir, 'STAR', 'results', 'montecarlo', 'star_full_mc_runs.csv'), 'TextType', 'string');
realAtk  = readtable(fullfile(rootDir, 'STAR', 'results', 'attack', 'star_realloc_attack_runs.csv'), 'TextType', 'string');
ablTable = readtable(fullfile(rootDir, 'STAR', 'results', 'ablations', 'star_ablation_runs.csv'), 'TextType', 'string');

writtenFiles = {};
writtenFiles = [writtenFiles, plotFig1AttackHeatmap(atkTable, cfgExp, 'STAR', outPlotDir)];
writtenFiles = [writtenFiles, plotFig2MCDistributions(mcTable, cfgExp, outPlotDir)];
writtenFiles = [writtenFiles, plotFig3MCMetrics(mcTable, cfgExp, outPlotDir)];
writtenFiles = [writtenFiles, plotFig4CriVsAttack(atkTable, cfgExp, outPlotDir)];
writtenFiles = [writtenFiles, plotFigStarAblations(atkTable, realAtk, ablTable, outPlotDir)];

fprintf('\n====================================================================================\n');
fprintf('  MAKE_STAR_PLOTS COMPLETE (%d files written to %s)\n', numel(writtenFiles), outPlotDir);
fprintf('====================================================================================\n');
for i = 1:numel(writtenFiles)
    fprintf('  - %s\n', writtenFiles{i});
end
fprintf('\n');
end

%% ======================= FIG 1: ATTACK HEATMAP =======================
function files = plotFig1AttackHeatmap(T, cfgExp, algoStr, outDir)
metricName  = cfgExp.metrics.primary;
stratLabels = {cfgExp.strategies.label};
stratCodes  = {cfgExp.strategies.code};
strengths   = cfgExp.attack.strengths;
scenarios   = cfgExp.scenarios.names;

nR = numel(stratCodes);
nC = numel(strengths);
meanMats = cell(1, numel(scenarios));
globalMin = inf;
globalMax = -inf;

for si = 1:numel(scenarios)
    sc = scenarios{si};
    M = zeros(nR, nC);
    for ri = 1:nR
        for ci = 1:nC
            mask = strcmpi(T.scenario, sc) & strcmpi(T.strategy_code, stratCodes{ri}) & ...
                   abs(T.strength - strengths(ci)) < 1e-9;
            vals = T.(metricName)(mask) * 100;
            M(ri, ci) = mean(vals);
        end
    end
    meanMats{si} = M;
    globalMin = min(globalMin, min(M(:)));
    globalMax = max(globalMax, max(M(:)));
end

cLow  = max(0, floor(globalMin - 1));
cHigh = min(100, ceil(globalMax + 1));
cmap = feval(cfgExp.plotting.colormap, 256);

hFig = figure('Name', sprintf('%s Figure 1: Attack Matrix Heatmap', algoStr), 'Color', 'w', ...
    'Visible', 'off', 'Position', [80, 80, 1280, 520]);
try hFig.Theme = 'light'; catch, end
colormap(hFig, cmap);

tl = tiledlayout(hFig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, sprintf('%s — Task Completion Rate Across Attack Strategies & Strengths', algoStr), ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0], 'Interpreter', 'none');
subtitle(tl, sprintf('n = %d paired seeds per cell | Travel: 5 m/s | Deadlines: finite | Window: [%.2f, %.2f] | Colormap: %s', ...
    cfgExp.attack.nReps, cfgExp.attack.timingWindow(1), cfgExp.attack.timingWindow(2), cfgExp.plotting.colormap), ...
    'FontSize', 10, 'Color', [0.20 0.20 0.20], 'Interpreter', 'none');

for si = 1:numel(scenarios)
    sc    = scenarios{si};
    scDef = cfgExp.scenarios.(sc);
    slots = cfgExp.attack.realisedSlots.(sc);
    ax = nexttile(tl, si);
    M = meanMats{si};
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
    set(ax, 'XTick', 1:nC, 'XTickLabel', xLabels, 'YTick', 1:nR, 'YTickLabel', stratLabels, ...
        'FontSize', 10.5, 'FontWeight', 'bold', 'TickLength', [0 0]);
    xlabel(ax, 'Interruption Strength (fraction & realised slots)', 'FontWeight', 'bold');
    if si == 1; ylabel(ax, 'Attack Strategy', 'FontWeight', 'bold'); end
    title(ax, sprintf('%s (%d UAVs, %d tasks)', scDef.label, scDef.nUAV, scDef.nTasks), ...
        'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
    for ri = 1:nR
        for ci = 1:nC
            normVal = (M(ri, ci) - cLow) / max(1e-9, cHigh - cLow);
            cIdx = max(1, min(size(cmap, 1), round(normVal * (size(cmap, 1) - 1)) + 1));
            rgb = cmap(cIdx, :);
            lum = 0.2126 * rgb(1) + 0.7152 * rgb(2) + 0.0722 * rgb(3);
            if lum < 0.52; txtCol = [1 1 1]; else; txtCol = [0 0 0]; end
            text(ax, ci, ri, sprintf('%.2f%%', M(ri, ci)), ...
                'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
                'FontSize', 11.5, 'FontWeight', 'bold', 'Color', txtCol);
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

%% ======================= FIG 2: MC DISTRIBUTIONS =======================
function files = plotFig2MCDistributions(T, cfgExp, outDir)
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

hFig = figure('Name', 'STAR Figure 2: Monte Carlo Distributions', 'Color', 'w', ...
    'Visible', 'off', 'Position', [80, 80, 1240, 500]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, sprintf('STAR — Monte Carlo Completion Rate Distributions (%s, I = %.2f)', ...
    cfgExp.montecarlo.strategyLabel, cfgExp.montecarlo.strength), ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);

colors   = {[0.18, 0.48, 0.72], [0.82, 0.36, 0.18]};
maxY     = 0;
axesList = gobjects(1, numel(scenarios));

for si = 1:numel(scenarios)
    sc    = scenarios{si};
    scDef = cfgExp.scenarios.(sc);
    v = valsCell{si}; mu = mean(v); sd = std(v); n = numel(v);

    ax = nexttile(tl, si);
    axesList(si) = ax;
    hold(ax, 'on');
    h = histogram(ax, v, edges, 'FaceColor', colors{si}, 'EdgeColor', 'w', 'FaceAlpha', 0.80, ...
        'DisplayName', sprintf('n = %d runs', n));
    yTop = max(h.Values) * 1.18;
    maxY = max(maxY, yTop);

    p = patch(ax, [max(xMin, mu - sd), min(xMax, mu + sd), min(xMax, mu + sd), max(xMin, mu - sd)], ...
        [0, 0, yTop, yTop], colors{si}, 'FaceAlpha', 0.14, 'EdgeColor', 'none', ...
        'DisplayName', sprintf('±1 SD (%.2f%%)', sd));
    uistack(p, 'bottom');
    xline(ax, mu, 'k--', 'LineWidth', 2.0, 'DisplayName', sprintf('Mean = %.2f%%', mu));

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

%% ======================= FIG 3: MC METRICS SUMMARY =======================
function files = plotFig3MCMetrics(T, cfgExp, outDir)
ms        = cfgExp.plotting.mcSummary;
metrics   = ms.metrics;
zVal      = ms.zValue;
yBounds   = [0.4, 0.9];  % Extended upper bound to fit STAR R_task (~0.85) without clipping
scenarios = cfgExp.scenarios.names;
nM        = numel(metrics);
nSc       = numel(scenarios);
nExpected = cfgExp.montecarlo.nRuns;

means = zeros(nM, nSc); cis = zeros(nM, nSc);
for mi = 1:nM
    mName = metrics{mi};
    for si = 1:nSc
        sc = scenarios{si};
        mask = strcmpi(T.scenario, sc) & strcmpi(T.strategy_code, cfgExp.montecarlo.strategyCode) & ...
               abs(T.strength - cfgExp.montecarlo.strength) < 1e-9;
        vals = T.(mName)(mask);
        means(mi, si) = mean(vals);
        cis(mi, si)   = zVal * std(vals) / sqrt(nExpected);
    end
end

hFig = figure('Name', 'STAR Figure 3: Monte Carlo Summary Metrics', 'Color', 'w', ...
    'Visible', 'off', 'Position', [100, 100, 900, 560]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 1, 1, 'Padding', 'compact');
ax = nexttile(tl);
hold(ax, 'on');

colors  = {[0.18, 0.48, 0.72], [0.82, 0.36, 0.18]};
markers = {'o', 's'};
offsets = [-0.14, 0.14];

for mi = 1:(nM - 1)
    xline(ax, mi + 0.5, ':', 'Color', [0.82, 0.82, 0.82], 'LineWidth', 1.0, 'HandleVisibility', 'off');
end

legendHandles = gobjects(1, nSc);
for si = 1:nSc
    scDef = cfgExp.scenarios.(scenarios{si});
    xPos  = (1:nM) + offsets(si);
    col   = colors{si};
    for mi = 1:nM
        mu = means(mi, si); ci = cis(mi, si);
        plot(ax, [xPos(mi), xPos(mi)], [mu - ci, mu + ci], '-', 'Color', col, 'LineWidth', 2.2, 'HandleVisibility', 'off');
    end
    legendHandles(si) = plot(ax, xPos, means(:, si), markers{si}, ...
        'LineStyle', 'none', 'MarkerSize', 8.5, ...
        'MarkerFaceColor', col, 'MarkerEdgeColor', [0 0 0], 'LineWidth', 0.8, ...
        'DisplayName', scDef.label);
end

for mi = 1:nM
    for si = 1:nSc
        mu = means(mi, si);
        xTxt = mi + offsets(si) + sign(offsets(si)) * 0.045;
        if offsets(si) < 0; hAlign = 'right'; else; hAlign = 'left'; end
        text(ax, xTxt, mu, sprintf('%.3f', mu), ...
            'HorizontalAlignment', hAlign, 'VerticalAlignment', 'middle', ...
            'FontSize', 10, 'FontWeight', 'bold', 'Color', [0 0 0], ...
            'BackgroundColor', [1 1 1], 'Margin', 1.5);
    end
end

set(ax, 'XTick', 1:nM, 'XTickLabel', metrics, 'TickLabelInterpreter', 'none', ...
    'YTick', yBounds(1):0.05:yBounds(2), 'FontSize', 11, 'FontWeight', 'bold');
xlim(ax, [0.40, nM + 0.60]);
ylim(ax, yBounds);
ylabel(ax, 'Score (higher is better)', 'FontWeight', 'bold', 'Interpreter', 'none');
title(tl, sprintf('STAR — Monte Carlo summary: mean ± 95%% CI over %d runs (%s, strength %.2f)', ...
    nExpected, cfgExp.montecarlo.strategyLabel, cfgExp.montecarlo.strength), ...
    'FontSize', 13.5, 'FontWeight', 'bold', 'Color', [0 0 0], 'Interpreter', 'none');
lg = legend(ax, legendHandles, 'Location', 'southeast', 'Box', 'on', 'FontSize', 10);
lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.6 0.6 0.6];
grid(ax, 'on');
styleCleanAxes(ax);

files = saveFigurePng(hFig, outDir, 'fig3_mc_metrics', cfgExp.plotting.dpi);
end

%% ======================= FIG 4: CRI VS ATTACK =======================
function files = plotFig4CriVsAttack(T, cfgExp, outDir)
scenarios   = cfgExp.scenarios.names;
stratLabels = {cfgExp.strategies.label};
stratCodes  = {cfgExp.strategies.code};
strengths   = cfgExp.attack.strengths;
nSc = numel(scenarios); nSt = numel(stratCodes); nC = numel(strengths);
nReps = cfgExp.attack.nReps;
tCrit = 2.04523;

means = zeros(nSc, nSt, nC); cis = zeros(nSc, nSt, nC);
for si = 1:nSc
    sc = scenarios{si};
    for ri = 1:nSt
        for ci = 1:nC
            mask = strcmpi(T.scenario, sc) & strcmpi(T.strategy_code, stratCodes{ri}) & ...
                   abs(T.strength - strengths(ci)) < 1e-9;
            vals = T.CRI(mask);
            means(si, ri, ci) = mean(vals);
            cis(si, ri, ci)   = tCrit * std(vals) / sqrt(nReps);
        end
    end
end

hFig = figure('Name', 'STAR Figure 4: CRI vs Payload Slots Lost', 'Color', 'w', ...
    'Visible', 'off', 'Position', [80, 80, 1220, 560]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 1, nSc, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, 'STAR — CRI decreases as more payload slots are lost (Random, Balanced, Direct; mean ± 95% CI, 30 seeds)', ...
    'FontSize', 13, 'FontWeight', 'bold', 'Color', [0 0 0], 'Interpreter', 'none');

colors  = {[0.18, 0.48, 0.72], [0.18, 0.58, 0.42], [0.82, 0.36, 0.18]};
markers = {'o', 's', '^'};
dodges  = {[-0.08, 0, 0.08], [-0.16, 0, 0.16]};

for si = 1:nSc
    sc = scenarios{si}; scDef = cfgExp.scenarios.(sc); slots = cfgExp.attack.realisedSlots.(sc);
    ax = nexttile(tl, si);
    hold(ax, 'on');
    for ri = 1:nSt
        xVals = slots + dodges{si}(ri);
        errorbar(ax, xVals, squeeze(means(si, ri, :))', squeeze(cis(si, ri, :))', ['-' markers{ri}], ...
            'Color', colors{ri}, 'LineWidth', 1.8, 'MarkerSize', 7.5, ...
            'MarkerFaceColor', colors{ri}, 'CapSize', 5, 'DisplayName', stratLabels{ri});
    end
    xTickLabels = cell(1, nC);
    for ci = 1:nC
        xTickLabels{ci} = sprintf('%d\\newline(%.2f)', slots(ci), strengths(ci));
    end
    set(ax, 'XTick', slots, 'XTickLabel', xTickLabels, 'YTick', 0.4:0.05:0.85, 'FontSize', 10.5, 'FontWeight', 'bold');
    xlim(ax, [min(slots) - 0.65, max(slots) + 0.65]);
    ylim(ax, [0.4, 0.85]);
    xlabel(ax, 'Payload slots lost (interruption strength)', 'FontWeight', 'bold');
    if si == 1; ylabel(ax, 'CRI (higher is better)', 'FontWeight', 'bold'); end
    title(ax, sprintf('%s (%d UAVs, %d tasks)', scDef.label, scDef.nUAV, scDef.nTasks), ...
        'FontSize', 12, 'FontWeight', 'bold', 'Color', [0 0 0]);
    lg = legend(ax, 'Location', 'northeast', 'Box', 'on', 'FontSize', 9.5);
    lg.Color = [1 1 1]; lg.TextColor = [0 0 0]; lg.EdgeColor = [0.6 0.6 0.6];
    grid(ax, 'on');
    styleCleanAxes(ax);
end

files = saveFigurePng(hFig, outDir, 'fig4_cri_vs_attack', cfgExp.plotting.dpi);
end

%% ======================= FIG 5: STAR ABLATIONS =======================
function files = plotFigStarAblations(TfA, TrA, Tab, outDir)
rng(20261129, 'twister');
subMaskF = abs(TfA.strength - 0.55) < 1e-9 | abs(TfA.strength - 0.70) < 1e-9;
subMaskR = abs(TrA.strength - 0.55) < 1e-9 | abs(TrA.strength - 0.70) < 1e-9;
TfSub = TfA(subMaskF, :);
TrSub = TrA(subMaskR, :);

varKeys = {'A4_no_displace', 'A3_no_chains', 'A2_no_opp_cost', ...
           'A5_no_refine', 'A6_no_scarcity', 'A1_threshold_blind', 'A7_affected_only_screen'};
varLbls = {'A4: No Priority Displace', 'A3: No Reloc Chains', 'A2: No Opp-Cost Order', ...
           'A5: No Phase-C Refine', 'A6: No Scarcity Pricing', 'A1: Threshold-Blind', ...
           'A7: Local-Only Screen (vs Realloc)'};
nV = numel(varKeys);

hFig = figure('Name', 'STAR Component Ablations', 'Color', 'w', ...
    'Visible', 'off', 'Position', [60, 60, 1280, 740]);
try hFig.Theme = 'light'; catch, end
tl = tiledlayout(hFig, 2, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
title(tl, 'STAR — Component Ablation Impact on CRI (\Delta CRI with 95% Bootstrap CI, Strengths \{0.55, 0.70\})', ...
    'FontSize', 14, 'FontWeight', 'bold', 'Color', [0 0 0]);

scenarios = {'small', 'large'};
subsets   = { {'Overall (n = 180 / scen)', ''}, {'Direct Attack Only (n = 60 / scen)', 'directed'} };
colNeg = [0.76, 0.24, 0.16];
colPos = [0.16, 0.52, 0.36];
colNeu = [0.45, 0.45, 0.48];

for rIdx = 1:2
    subTitle = subsets{rIdx}{1};
    stratFilt = subsets{rIdx}{2};
    for si = 1:2
        sc = scenarios{si};
        ax = nexttile(tl, (rIdx - 1) * 2 + si);
        hold(ax, 'on');
        xline(ax, 0, '--', 'Color', [0.25 0.25 0.25], 'LineWidth', 1.3);

        means = zeros(1, nV); ciLo = zeros(1, nV); ciHi = zeros(1, nV);
        for vi = 1:nV
            vn = varKeys{vi};
            if strcmp(vn, 'A7_affected_only_screen')
                TrefBase = TrSub;
            else
                TrefBase = TfSub;
            end
            if isempty(stratFilt)
                mRef = strcmpi(TrefBase.scenario, sc);
                mV   = strcmpi(Tab.variant, vn) & strcmpi(Tab.scenario, sc);
            else
                mRef = strcmpi(TrefBase.scenario, sc) & strcmpi(TrefBase.strategy_code, stratFilt);
                mV   = strcmpi(Tab.variant, vn) & strcmpi(Tab.scenario, sc) & strcmpi(Tab.strategy_code, stratFilt);
            end
            d = Tab.CRI(mV) - TrefBase.CRI(mRef);
            means(vi) = mean(d);
            [lo, hi] = bootCI(d, 2000);
            ciLo(vi) = lo; ciHi(vi) = hi;
        end

        for vi = 1:nV
            yPos = nV - vi + 1;
            if ciHi(vi) < 0
                c = colNeg;
            elseif ciLo(vi) > 0
                c = colPos;
            else
                c = colNeu;
            end
            barh(ax, yPos, means(vi), 0.58, 'FaceColor', c, 'FaceAlpha', 0.80, 'EdgeColor', 'none');
            plot(ax, [ciLo(vi), ciHi(vi)], [yPos, yPos], '-', 'Color', [0 0 0], 'LineWidth', 1.6);
            plot(ax, [ciLo(vi), ciLo(vi)], [yPos-0.15, yPos+0.15], '-', 'Color', [0 0 0], 'LineWidth', 1.3);
            plot(ax, [ciHi(vi), ciHi(vi)], [yPos-0.15, yPos+0.15], '-', 'Color', [0 0 0], 'LineWidth', 1.3);
            if means(vi) <= 0
                txtX = ciLo(vi) - 0.0012; hAl = 'right';
            else
                txtX = ciHi(vi) + 0.0012; hAl = 'left';
            end
            text(ax, txtX, yPos, sprintf('%+.4f', means(vi)), ...
                'HorizontalAlignment', hAl, 'VerticalAlignment', 'middle', ...
                'FontSize', 8.5, 'FontWeight', 'bold', 'Color', [0 0 0]);
        end

        set(ax, 'YTick', 1:nV, 'YTickLabel', fliplr(varLbls), 'FontSize', 9.5, 'FontWeight', 'bold');
        xlim(ax, [-0.045, 0.019]);
        ylim(ax, [0.3, nV + 0.7]);
        if si == 2; set(ax, 'YTickLabel', {}); end
        title(ax, sprintf('%s — %s', upper(sc), subTitle), 'FontSize', 11.5, 'FontWeight', 'bold', 'Color', [0 0 0]);
        if rIdx == 2
            xlabel(ax, '\Delta CRI relative to intact STAR baseline (negative = component essential)', 'FontWeight', 'bold');
        end
        grid(ax, 'on');
        styleCleanAxes(ax);
    end
end

files = saveFigurePng(hFig, outDir, 'fig_star_ablations', 300);
end

%% ======================= HELPERS =======================
function [lo, hi] = bootCI(d, nBoot)
nD = numel(d);
bm = zeros(nBoot, 1);
for b = 1:nBoot
    bm(b) = mean(d(randi(nD, nD, 1)));
end
lo = calcPrctile(bm, 2.5);
hi = calcPrctile(bm, 97.5);
end

function val = calcPrctile(x, pct)
xs = sort(x(:));
n = numel(xs);
if n == 0; val = NaN; elseif n == 1; val = xs(1);
else
    pos = (pct / 100) * n + 0.5;
    if pos <= 1; val = xs(1);
    elseif pos >= n; val = xs(n);
    else
        lo = floor(pos); hi = ceil(pos);
        val = xs(lo) + (pos - lo) * (xs(hi) - xs(lo));
    end
end
end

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
