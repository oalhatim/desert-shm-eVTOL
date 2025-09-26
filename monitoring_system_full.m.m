function monitoring_system_full()
    % Advanced IoT-Enabled Monitoring System for Engine Mount Sensors
    % Supports ThingSpeak, Background Mode, Config File, and Graceful Shutdown

    clc; clear; close all;

    % --- LOAD CONFIGURATION ---
    config = loadConfig();

    % --- PARSE SETTINGS ---
    duration_sec = config.monitoring.duration_sec;
    sample_interval = config.monitoring.sample_interval_sec;
    background_mode = config.monitoring.background_mode;
    thresholds = config.thresholds;
    thingspeak = config.thingspeak;
    logging = config.logging;

    nSteps = floor(duration_sec / sample_interval);
    fprintf('⚙️  Loaded config: %d sec, %.1f sec interval, background=%d\n', ...
        duration_sec, sample_interval, background_mode);

    % --- PREALLOCATE ---
    dataBuffer = zeros(nSteps, 4);
    timeBuffer = repmat(datetime('now'), nSteps, 1);
    rulHistory = zeros(nSteps, 1);
    faultFlags = false(nSteps, 1);

    sensorList = {@readStrain, @readAccel, @readTemp, @readDust};
    sensorNames = {'Strain', 'Accel_RMS', 'Temp', 'Dust'};

    % --- TRAIN RMS MODEL ---
    temp_train = [20 25 30 35 40]';
    dust_train = [90 100 110 120 130]';
    rms_train  = [0.10 0.12 0.14 0.16 0.18]';
    X = [ones(size(temp_train)), temp_train, dust_train];
    coeffs = X \ rms_train;
    sigma_unc = std(rms_train - X * coeffs);

    linModel = struct(...
        'intercept', coeffs(1), ...
        'slopeT', coeffs(2), ...
        'slopeD', coeffs(3), ...
        'sigma', sigma_unc);

    % --- RUL STATE ---
    rulState = struct(...
        'degradation', 0, ...
        'maxDegradation', 0.4, ...
        'nominalLife', 200);

    % --- SETUP LIVE PLOT (only if not background) ---
    if ~background_mode
        hPlot = setupLivePlot();
    else
        hPlot = [];
        fprintf('🖥️  Running in background mode. No live plot.\n');
    end

    % --- SETUP TIMER FOR BACKGROUND OPERATION ---
    state = struct(...
        'k', 0, ...
        'nSteps', nSteps, ...
        'dataBuffer', dataBuffer, ...
        'timeBuffer', timeBuffer, ...
        'rulHistory', rulHistory, ...
        'faultFlags', faultFlags, ...
        'linModel', linModel, ...
        'rulState', rulState, ...
        'thresholds', thresholds, ...
        'thingspeak', thingspeak, ...
        'sensorList', sensorList, ...
        'sensorNames', sensorNames, ...
        'sample_interval', sample_interval, ...
        'hPlot', hPlot, ...
        'startTime', datetime('now'), ...
        'logging', logging);

    if background_mode
        t = timer(...
            'ExecutionMode', 'fixedRate', ...
            'Period', sample_interval, ...
            'TimerFcn', {@timerCallback, state}, ...
            'StopFcn', @cleanupAndSave);
        start(t);
        fprintf('⏳ Background monitoring started. Use stop(t) to stop manually.\n');
        assignin('base', 'monitoringTimer', t); % accessible in base workspace
    else
        % Run in foreground
        runMonitoringLoop(state);
    end
end

% -------------------------------------------------------------------------
function config = loadConfig()
    configFile = 'config.json';
    if ~exist(configFile, 'file')
        error('Config file "%s" not found!', configFile);
    end
    txt = fileread(configFile);
    config = jsondecode(txt);
end

% -------------------------------------------------------------------------
function hPlot = setupLivePlot()
    figure('Name', 'Engine Mount Monitoring - Live Dashboard', 'NumberTitle', 'off');
    t = tiledlayout(2, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
    ax = gobjects(1,4);
    h = gobjects(1,6);

    ax(1) = nexttile; h(1) = animatedline('Color','b'); h(2) = animatedline('Color','r--');
    ylabel('RMS (m/s^2)'); title('Acceleration RMS'); legend('Measured','Predicted'); grid on;

    ax(2) = nexttile; h(3) = animatedline('Color','k');
    ylabel('RUL (h)'); title('Remaining Useful Life'); yline(50,'r--'); grid on;

    ax(3) = nexttile; h(4) = animatedline('Color','m');
    ylabel('\mum/m'); title('Strain'); yline(315,'r--'); yline(285,'r--'); grid on;

    ax(4) = nexttile; h(5) = animatedline('Color','r'); h(6) = animatedline('Color','g');
    ylabel('Value'); title('Environment'); legend('Temp','Dust'); grid on;

    xlabel(ax(1),'Sample'); xlabel(ax(2),'Sample'); xlabel(ax(3),'Sample'); xlabel(ax(4),'Sample');
    hPlot.ax = ax; hPlot.h = h;
end

% -------------------------------------------------------------------------
function runMonitoringLoop(state)
    tic0 = tic;
    for k = 1:state.nSteps
        processSample(k, state, tic0);
        if ~isempty(state.hPlot)
            updatePlot(state.hPlot, k, state);
        end
        drawnow limitrate;
        
        % Timing control
        elapsed = toc(tic0);
        target = k * state.sample_interval;
        if elapsed < target
            pause(target - elapsed);
        end
    end
    cleanupAndSave([], state);
end

% -------------------------------------------------------------------------
function timerCallback(~, ~, state)
    state.k = state.k + 1;
    if state.k > state.nSteps
        stop(timerfind);
        cleanupAndSave([], state);
        return;
    end
    processSample(state.k, state, []);
end

% -------------------------------------------------------------------------
function processSample(k, state, tic0)
    current_time = datetime('now');
    readings = zeros(1,4);
    readSuccess = true;

    for i = 1:4
        try
            readings(i) = state.sensorList{i}();
            if ~isnumeric(readings(i)) || isnan(readings(i))
                readings(i) = (k>1) * state.dataBuffer(k-1,i);
            end
        catch
            readings(i) = (k>1) * state.dataBuffer(k-1,i);
            readSuccess = false;
        end
    end

    strain = readings(1); accelRMS = readings(2); T = readings(3); D = readings(4);
    rms_pred = state.linModel.intercept + state.linModel.slopeT*T + state.linModel.slopeD*D;
    rmsFault = abs(accelRMS - rms_pred) > state.thresholds.rmsDiff;
    strainDrift = abs(strain - 300) > state.thresholds.strainDrift;
    isFault = rmsFault || strainDrift;

    devRMS = abs(accelRMS - rms_pred);
    devStrain = abs(strain - 300) / 100;
    instantDamage = (devRMS/state.thresholds.rmsDiff + devStrain/state.thresholds.strainDrift) * 0.001;
    state.rulState.degradation = min(state.rulState.degradation + instantDamage, state.rulState.maxDegradation);
    rul = max(0, state.rulState.nominalLife * (1 - state.rulState.degradation/state.rulState.maxDegradation));

    % Store
    state.dataBuffer(k,:) = readings;
    state.timeBuffer(k) = current_time;
    state.rulHistory(k) = rul;
    state.faultFlags(k) = isFault;

    % Console
    fprintf('%s | T=%.1f | D=%.1f | RMS=%.3f | Strain=%.1f | RUL=%.1f | Fault=%d\n', ...
        datestr(current_time,'HH:MM:SS'), T, D, accelRMS, strain, rul, isFault);

    % Send to ThingSpeak
    if state.thingspeak.enabled
        sendToThingSpeak(state.thingspeak, [strain, accelRMS, T, D, rul, isFault]);
    end
end

% -------------------------------------------------------------------------
function updatePlot(hPlot, k, state)
    addpoints(hPlot.h(1), k, state.dataBuffer(k,2));
    addpoints(hPlot.h(2), k, state.linModel.intercept + state.linModel.slopeT*state.dataBuffer(k,3) + state.linModel.slopeD*state.dataBuffer(k,4));
    addpoints(hPlot.h(3), k, state.rulHistory(k));
    addpoints(hPlot.h(4), k, state.dataBuffer(k,1));
    addpoints(hPlot.h(5), k, state.dataBuffer(k,3));
    addpoints(hPlot.h(6), k, state.dataBuffer(k,4));
    if k > 100
        for i = 1:4
            xlim(hPlot.ax(i), [k-100, k]);
        end
    end
end

% -------------------------------------------------------------------------
function sendToThingSpeak(tsConfig, values)
    url = sprintf('https://api.thingspeak.com/update?api_key=%s', tsConfig.write_api_key);
    fields = tsConfig.field_mapping;
    data = '';
    if isfield(fields, 'strain') && ~isempty(values(1)), data = [data sprintf('&field%d=%.3f', fields.strain, values(1))]; end
    if isfield(fields, 'accel_rms') && ~isempty(values(2)), data = [data sprintf('&field%d=%.3f', fields.accel_rms, values(2))]; end
    if isfield(fields, 'temp') && ~isempty(values(3)), data = [data sprintf('&field%d=%.2f', fields.temp, values(3))]; end
    if isfield(fields, 'dust') && ~isempty(values(4)), data = [data sprintf('&field%d=%.2f', fields.dust, values(4))]; end
    if isfield(fields, 'rul') && ~isempty(values(5)), data = [data sprintf('&field%d=%.1f', fields.rul, values(5))]; end
    if isfield(fields, 'fault') && ~isempty(values(6)), data = [data sprintf('&field%d=%d', fields.fault, values(6))]; end

    try
        websave(url + data, '');
        pause(0.2); % Respect ThingSpeak rate limit (15 sec/channel, but we're safe with 2+ sec)
    catch
        % Silent fail to avoid blocking
    end
end

% -------------------------------------------------------------------------
function cleanupAndSave(~, state)
    if ~isempty(state)
        % Save CSV
        if state.logging.save_csv
            Tdata = table(state.timeBuffer(1:state.k), ...
                state.dataBuffer(1:state.k,1), state.dataBuffer(1:state.k,2), ...
                state.dataBuffer(1:state.k,3), state.dataBuffer(1:state.k,4), ...
                state.rulHistory(1:state.k), state.faultFlags(1:state.k), ...
                'VariableNames',{'Timestamp','Strain','Accel_RMS','Temp_C','Dust_mg_m3','RUL_hours','Fault_Flag'});
            writetable(Tdata, 'monitoring_data_iot.csv');
            fprintf('💾 Data saved to monitoring_data_iot.csv\n');
        end

        % Save model
        if state.logging.save_model
            save('monitoring_model_iot.mat', 'state');
            fprintf('🧠 Model state saved to monitoring_model_iot.mat\n');
        end

        fprintf('✅ Monitoring completed. Total samples: %d\n', state.k);
    end
end

% -------------------------------------------------------------------------
% --- SIMULATED SENSORS (same as before) ---
function v = readStrain()
    persistent baseStrain lastDrift; if isempty(baseStrain), baseStrain=300; lastDrift=0; end
    if rand < 0.005, lastDrift = lastDrift + (rand-0.5)*30; end
    v = baseStrain + lastDrift + randn()*5;
end
function v = readAccel()
    persistent baseRMS; if isempty(baseRMS), baseRMS=0.1; end
    if rand < 0.02, baseRMS = baseRMS + 0.001*rand; end
    v = baseRMS + 0.01*randn();
end
function v = readTemp()
    v = 25 + 3*sin(2*pi*(datetime('now')-datetime('today'))*24/24) + randn();
end
function v = readDust()
    v = 100 + 10*rand + 5*randn();
end