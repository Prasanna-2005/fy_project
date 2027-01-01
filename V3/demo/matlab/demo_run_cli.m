function demo_run_cli(scenarioPath, method, outPath)
% DEMO_RUN_CLI  File-in / file-out entry point for the Python bridge.
%   demo_run_cli(scenarioJson, method, logJson)

if nargin < 2 || isempty(method)
    method = 'both';
end
if nargin < 3 || isempty(outPath)
    error('demo_run_cli:missingOut', 'Output JSON path is required.');
end

thisDir = fileparts(mfilename('fullpath'));
addpath(thisDir);

cfg = demo_build_cfg(scenarioPath);
logOut = demo_run(cfg, method);

txt = jsonencode(logOut);
fid = fopen(outPath, 'w');
if fid < 0
    error('demo_run_cli:writeFailed', 'Could not write %s', outPath);
end
cleaner = onCleanup(@() fclose(fid)); %#ok<NASGU>
fwrite(fid, txt, 'char');
end
