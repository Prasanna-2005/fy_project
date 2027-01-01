function out = overload_counter(action, i, isOver)
% OVERLOAD_COUNTER  v2-fixes logging only (does not affect behaviour).
%   overload_counter('reset')          clears counters at the start of a run
%   overload_counter('step', i, flag)  records one on-station execution step of UAV i
%   out = overload_counter('get')      returns [execSteps, overSteps, activations]
% execSteps:   UAV-steps spent on station executing a task.
% overSteps:   of those, steps where the UAV queue length exceeded nominal
%              capacity (the condition under which stretched_exec slows execution).
% activations: times a UAV's execution went from not-overloaded to overloaded.
persistent execSteps overSteps activations prevOver
if isempty(execSteps)
    execSteps = 0; overSteps = 0; activations = 0; prevOver = [];
end
out = [];
switch action
    case 'reset'
        execSteps = 0; overSteps = 0; activations = 0; prevOver = [];
    case 'step'
        if numel(prevOver) < i
            prevOver(i) = false;
        end
        execSteps = execSteps + 1;
        if isOver
            overSteps = overSteps + 1;
            if ~prevOver(i)
                activations = activations + 1;
            end
        end
        prevOver(i) = isOver;
    case 'get'
        out = [execSteps, overSteps, activations];
end
end
