% ---- Smooth blend test (rules: docs/blend_rules.md) ----
% Test A (gust) and Test B (trim runaway) in six modes:
% 0 truth, 1 lookup only, 2 GP only, 3 GP + gate, 4 range rule, 5 smooth blend. Run ONCE.
mdl = 'aircraft_6dof_cl';
load_system(mdl);

% The model must log the moment M (To Workspace block, variable M_log)
tw = find_system(mdl, 'BlockType', 'ToWorkspace', 'VariableName', 'M_log');
if isempty(tw)
    error('No To Workspace block with variable M_log. Add it on the M output first.');
end
set_param(tw{1}, 'SaveFormat', 'Structure With Time', 'MaxDataPoints', 'inf');

if exist('blend_test_output.txt', 'file'), delete('blend_test_output.txt'); end
diary('blend_test_output.txt');

scopes = {'Scope', 'Scope1', 'Scope2'};
for k = 1:numel(scopes)
    set_param([mdl '/' scopes{k}], 'DataLogging', 'on', ...
        'DataLoggingVariableName', ['log_' scopes{k}], ...
        'DataLoggingSaveFormat', 'Structure with time');
end

%         name         fault settings          run time  fixed step
tests = { 'A_gust',    '[10 2 0.5 0 0 1]',    20,       0.005;
          'B_runaway', '[0 0 1 0.065 5 30]',  90,       0.01 };
modeNames = {'0 truth', '1 lookup only', '2 GP only', '3 GP + gate', '4 range rule', '5 smooth blend'};
nM = numel(modeNames);

% Earlier results for modes 0-4 (docs/range_test_output.txt):
% [max pitch (deg), max altitude diff (m), max speed diff (%), peak alpha (deg), time above 15 deg (s)]
ref = struct( ...
    'A_gust',    [  8.6  0.00  0.0  18.16  0.15;   8.4  2.39  1.8  18.06  0.15;   8.3  2.85  2.5  17.89  0.15; ...
                    8.4  2.28  1.9  18.04  0.15;   8.4  2.27  1.9  18.04  0.15], ...
    'B_runaway', [ 25.1  0.00  0.0  16.94 58.67;  25.8 10.49  6.9  18.12 58.97; 179.8 62.59 90.0 162.82 34.75; ...
                   26.1 10.47  7.0  18.14 58.92;  25.9 10.45  7.0  18.16 58.92]);
% Earlier refusal times [mode 3, mode 4] (s)
refRefuse = struct('A_gust', [0.10 0.15], 'B_runaway', [58.38 58.92]);
fmt = {'%.1f', '%.2f', '%.1f', '%.2f', '%.2f'};

for k = 1:size(tests,1)
    tname = tests{k,1};  tEnd = tests{k,3};
    set_param([mdl '/fault_const'], 'Value', tests{k,2});
    set_param(mdl, 'SolverType', 'Fixed-step', 'Solver', 'ode4', ...
        'FixedStep', num2str(tests{k,4}), 'StopTime', num2str(tEnd));

    tq = (0:0.05:tEnd)';
    alt = zeros(numel(tq), nM); spd = alt; pit = alt; alp = alt; gat = alt; mom = alt;
    dMdt = zeros(1, nM);  dMstep = zeros(1, nM);

    for m = 0:nM-1
        set_param([mdl '/mode_const'], 'Value', num2str(m));
        tic;
        out = sim(mdl);
        pos = out.get('log_Scope');  ang = out.get('log_Scope1');  vel = out.get('log_Scope2');
        al  = out.get('alpha_log');  gt  = out.get('gate_log');    ml  = out.get('M_log');
        alt(:,m+1) = -resample1(pos.time, pos.signals.values(:,3), tq);
        v = vel.signals.values;
        spd(:,m+1) = resample1(vel.time, sqrt(sum(v.^2, 2)), tq);
        pit(:,m+1) = resample1(ang.time, ang.signals.values(:,2), tq) * 180/pi;
        alp(:,m+1) = resample1(al.time, al.signals.values(:), tq);
        gat(:,m+1) = resample1(gt.time, gt.signals.values(:), tq);

        % Pitching moment (2nd element of M), from the raw log at every solver step
        mv = ml.signals.values;
        if ndims(mv) == 3
            mv = squeeze(mv(2,1,:));
        else
            mv = mv(:,2);
        end
        mt = ml.time(:);  mv = mv(:);
        dt = diff(mt);  dm = diff(mv);  ok_dt = dt > 0;
        dMdt(m+1)   = max(abs(dm(ok_dt) ./ dt(ok_dt)));   % largest |dM/dt|, N m/s
        dMstep(m+1) = max(abs(dm(ok_dt)));                % largest one-step change, N m
        mom(:,m+1)  = resample1(mt, mv, tq);
        fprintf('%s, mode %d finished (%.0f s)\n', tname, m, toc);
    end

    pMax  = max(abs(pit));
    aDiff = max(abs(alt - alt(:,1)));
    sDiff = max(abs(spd - spd(:,1)) ./ spd(:,1)) * 100;
    aPeak = max(alp);
    tHigh = trapz(tq, double(alp > 15));
    refuse     = trapz(tq, double(gat < 0.5));
    refuseHigh = trapz(tq, double(gat < 0.5 & alp > 15));

    fprintf('\n===== Test %s (%d s), compared with the truth run =====\n', tname, tEnd);

    % Repeat check: modes 0-4 must match the earlier run (docs/blend_rules.md)
    R = ref.(tname);
    now5 = [pMax(1:5)' aDiff(1:5)' sDiff(1:5)' aPeak(1:5)' tHigh(1:5)'];
    ok = true;
    for m = 1:5
        for j = 1:5
            a = sprintf(fmt{j}, now5(m,j));  b = sprintf(fmt{j}, R(m,j));
            if ~strcmp(a, b)
                ok = false;
                fprintf('REPEAT CHECK: mode %d, value %d is %s, earlier %s\n', m-1, j, a, b);
            end
        end
    end
    RR = refRefuse.(tname);
    for j = 1:2
        a = sprintf('%.2f', refuse(3+j));  b = sprintf('%.2f', RR(j));
        if ~strcmp(a, b)
            ok = false;
            fprintf('REPEAT CHECK: mode %d refusal time is %s s, earlier %s s\n', 2+j, a, b);
        end
    end
    if ok
        fprintf('Repeat check: modes 0-4 match docs/range_test_output.txt\n');
        nShow = nM;
    else
        fprintf('Repeat check FAILED. Mode 5 is not reported (docs/blend_rules.md).\n');
        nShow = 5;
    end

    fprintf('Limits: pitch within +-30 deg, altitude within 10 m of truth, airspeed within 20%% of truth\n');
    if aPeak(1) > 18
        fprintf('VALIDITY: the truth run went above 18 deg (max %.2f). Truth is outside its data there.\n', aPeak(1));
    end
    for c = 1:nShow
        fprintf('Mode %s\n', modeNames{c});
        fprintf('  Max pitch %.1f deg -> %s | Max altitude diff %.2f m -> %s | Max speed diff %.1f %% -> %s\n', ...
            pMax(c), pf(pMax(c) <= 30), aDiff(c), pf(aDiff(c) <= 10), sDiff(c), pf(sDiff(c) <= 20));
        fprintf('  Peak alpha %.2f deg, time above 15 deg %.2f s\n', aPeak(c), tHigh(c));
    end
    fprintf('Gate (mode 3) refused the GP for %.2f s (%.2f s while alpha > 15 deg)\n', refuse(4), refuseHigh(4));
    fprintf('Range rule (mode 4) refused the GP for %.2f s (%.2f s while alpha > 15 deg)\n', refuse(5), refuseHigh(5));
    fprintf('Largest |dM/dt|: mode 3 %.3f N m/s | mode 4 %.3f N m/s\n', dMdt(4), dMdt(5));

    if ok
        w5 = gat(:,6);
        tPart = trapz(tq, double(w5 < 1 - 1e-9));
        tZero = trapz(tq, double(w5 <= 1e-9));
        fprintf('\n--- Smooth blend (mode 5) ---\n');
        fprintf('Time with w < 1 (GP partly or fully refused): %.2f s\n', tPart);
        fprintf('Time with w = 0 (GP fully refused): %.2f s\n', tZero);
        fprintf('Largest |dM/dt|: mode 5 %.3f N m/s (mode 3 %.3f) -> %s\n', ...
            dMdt(6), dMdt(4), ternary(dMdt(6) < dMdt(4), 'smoother than mode 3', 'NOT smoother than mode 3'));
        fprintf('Mode 5 minus mode 3: max altitude diff %+.2f m, max speed diff %+.1f %%, max pitch %+.1f deg\n', ...
            aDiff(6) - aDiff(4), sDiff(6) - sDiff(4), pMax(6) - pMax(4));
        fprintf('Extra (not in the locked rules): largest one-step change of M: mode 3 %.4f, mode 4 %.4f, mode 5 %.4f N m\n', ...
            dMstep(4), dMstep(5), dMstep(6));
    end

    % ---- Plot ----
    figure('Position', [100 100 900 950]);
    lbl = {'Altitude (m)', 'Total speed (m/s)', 'Angle of attack (deg)', 'Pitch (deg)', 'Pitching moment (N m)'};
    dat = {alt, spd, alp, pit, mom};
    sty = {'k-', 'b-', 'r-', 'g--', 'm:', 'c-.'};
    for p = 1:5
        subplot(5,1,p); hold on;
        if p == 5, cols = 4:nShow; else, cols = 1:nShow; end   % moment: modes 3 to 5 only
        for c = cols
            plot(tq, dat{p}(:,c), sty{c}, 'LineWidth', 1.5);
        end
        if p == 3, yline(15, ':', '15 deg (edge of training data)'); end
        grid on; ylabel(lbl{p});
        if p == 1, title(['Smooth blend test ' strrep(tname, '_', ' ')]); legend(modeNames(1:nShow), 'Location', 'best'); end
        if p == 5, legend(modeNames(cols), 'Location', 'best'); end
    end
    xlabel('Time (s)');
    saveas(gcf, ['blend_' tname '.png']);
    fprintf('saved blend_%s.png\n', tname);
end

diary off;

% Leave the model in normal flight with the automatic solver
set_param([mdl '/mode_const'], 'Value', '3');
set_param([mdl '/fault_const'], 'Value', '[0 0 1 0 0 1]');
set_param(mdl, 'SolverType', 'Variable-step', 'Solver', 'VariableStepAuto', 'StopTime', '10');

function y = resample1(t, x, tq)
    [t, i] = unique(t);
    y = interp1(t, x(i), tq, 'linear', 'extrap');
end

function s = pf(ok)
    if ok, s = 'PASS'; else, s = 'FAIL'; end
end

function s = ternary(c, a, b)
    if c, s = a; else, s = b; end
end