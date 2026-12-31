function [m, queueLen] = official_metrics(result, cfg)
% OFFICIAL_METRICS  Metrics saved by the main runners for every method.
%   [m, queueLen] = official_metrics(result, cfg)
%   result must come from sim(cfg, ...) with cfg.logTrace = true.
%
%   m         result.metrics, with R_task, R_time and CRI set to the BDTR paper's
%             Eqs. 5, 6 and 7 (see paper_exact_metrics.m and README.md here).
%   queueLen  uint8 matrix, one row per 1 s tick and one column per UAV.
%
%   sim.m also returns this project's own scores under the names R_task, R_time
%   and CRI. They are replaced or removed here so that the two are never mixed.
%   The own scores are reported only in V2/studies/own_metrics/.

OWN_FIELDS = {'throughputRecovery', 'meanPostCompTime', 'R_time_legacy', 'CRI_legacy'};

[pe, queueLen] = paper_exact_metrics(result, cfg);
m = rmfield(result.metrics, OWN_FIELDS);
for f = fieldnames(pe)'
    m.(f{1}) = pe.(f{1});
end
end
