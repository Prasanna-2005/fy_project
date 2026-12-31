function [T, names] = add_metric_aliases(T)
% ADD_METRIC_ALIASES  Clearly named copies of the project's own metrics.
%   T = add_metric_aliases(T)      appends the alias columns to a result table
%   [~, names] = add_metric_aliases()   returns only the names and labels
%
%   The old column names come from the BDTR paper, but these are our own measures,
%   not the paper's Eqs. 5-7 (for those see paper_exact_metrics.m). The old columns
%   stay, so existing CSVs and scripts keep working.
%
%   Old column          New column                  What it measures
%   R_task              priorityCompletionScore     priority-weighted completion, plus a
%                                                   small bonus for salvaged tasks
%   R_time              completionTimeScore         how early tasks finish after the first
%                                                   failure; unfinished tasks count as tEnd
%   CRI                 completionTimelinessScore   50/50 mean of the two scores above
%   throughputRecovery  salvageFraction             share of at-risk tasks still completed

names = struct( ...
    'old',   {'R_task', 'R_time', 'CRI', 'throughputRecovery'}, ...
    'new',   {'priorityCompletionScore', 'completionTimeScore', 'completionTimelinessScore', 'salvageFraction'}, ...
    'label', {'Priority-weighted completion', 'Post-failure completion-time score', ...
              'Completion-timeliness score', 'Salvage fraction'});
if nargin < 1
    T = [];
    return;
end
for k = 1:numel(names)
    if ismember(names(k).old, T.Properties.VariableNames)
        T.(names(k).new) = T.(names(k).old);
    end
end
end
