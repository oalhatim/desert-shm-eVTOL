classdef EngineMonitorApp < matlab.apps.AppBase

    % Properties that correspond to app components
    properties (Access = public)
        UIFigure          matlab.ui.Figure
        StartButton       matlab.ui.control.Button
        StopButton        matlab.ui.control.Button
        StatusLabel       matlab.ui.control.Label
        LogText           matlab.ui.control.TextArea
        RMSAxes           matlab.ui.control.UIAxes
        RULAxes           matlab.ui.control.UIAxes
        DurationSpinner   matlab.ui.control.Spinner
        IntervalSpinner   matlab.ui.control.Spinner
        ThingSpeakCheckBox matlab.ui.control.CheckBox
        APIKeyEdit        matlab.ui.control.TextArea
        ChannelIDEdit     matlab.ui.control.NumericEditField
        OpenPDFButton     matlab.ui.control.Button
    end

    % Private properties
    properties (Access = private)
        monitoringTimer   timer
        dataBuffer        double
        timeBuffer        datetime
        rulHistory        double
        faultFlags        logical
        k                 double
        nSteps            double
        linModel          struct
        rulState          struct
        thresholds        struct
        lastPDFPath       string
    end

    % Callbacks
    methods (Access = private)

        % Startup function
        function startupFcn(app)
            app.StatusLabel.Text = 'Status: Idle';
            app.StopButton.Enable = 'off';
            app.lastPDFPath = "";
        end

        % Start Button
        function StartButtonPushed(app, ~)
            app.StartButton.Enable = 'off';
            app.StopButton.Enable = 'on';
            app.StatusLabel.Text = 'Status: Initializing...';
            drawnow;

            % Load settings from UI
            duration_sec = app.DurationSpinner.Value;
            sample_interval = app.IntervalSpinner.Value;
            app.nSteps = floor(duration_sec / sample_interval);
            app.k = 0;

            % Thresholds
            app.thresholds = struct(...
                'rmsDiff', 0.05, ...
                'strainDrift', 15, ...
                'rulWarn', 50);

            % Preallocate
            app.dataBuffer = zeros(app.nSteps, 4);
            app.timeBuffer = repmat(datetime('now'), app.nSteps, 1);
            app.rulHistory = zeros(app.nSteps, 1);
            app.faultFlags = false(app.nSteps, 1);

            % Train model
            temp_train = [20 25 30 35 40]';
            dust_train = [90 100 110 120 130]';
            rms_train  = [0.10 0.12 0.14 0.16 0.18]';
            X = [ones(size(temp_train)), temp_train, dust_train];
            coeffs = X \ rms_train;
            app.linModel = struct(...
                'intercept', coeffs(1), ...
                'slopeT', coeffs(2), ...
                'slopeD', coeffs(3), ...
                'sigma', std(rms_train - X*coeffs));

            app.rulState = struct(...
                'degradation', 0, ...
                'maxDegradation', 0.4, ...
                'nominalLife', 200);

            % Clear plots
            cla(app.RMSAxes); cla(app.RULAxes);
            xlabel(app.RMSAxes, 'Sample'); ylabel(app.RMSAxes, 'RMS (m/s^2)');
            xlabel(app.RULAxes, 'Sample'); ylabel(app.RULAxes, 'RUL (hours)');
            yline(app.RULAxes, 50, 'r--', 'Warning Threshold');
            grid(app.RMSAxes, 'on'); grid(app.RULAxes, 'on');

            % Start timer
            app.monitoringTimer = timer(...
                'ExecutionMode', 'fixedRate', ...
                'Period', sample_interval, ...
                'TimerFcn', @app.timerCallback, ...
                'StopFcn', @app.cleanupAndGenerateReport);
            start(app.monitoringTimer);
            app.StatusLabel.Text = 'Status: Monitoring...';
            app.LogText.Value = [app.LogText.Value; "Monitoring started."];
        end

        % Timer callback (one sample)
        function timerCallback(app, ~, ~)
            app.k = app.k + 1;
            if app.k > app.nSteps
                stop(app.monitoringTimer);
                return;
            end

            % Simulate sensors
            strain = readStrain();
            accelRMS = readAccel();
            T = readTemp();
            D = readDust();

            % Predict
            rms_pred = app.linModel.intercept + app.linModel.slopeT*T + app.linModel.slopeD*D;
            rmsFault = abs(accelRMS - rms_pred) > app.thresholds.rmsDiff;
            strainDrift = abs(strain - 300) > app.thresholds.strainDrift;
            isFault = rmsFault || strainDrift;

            % Update RUL
            devRMS = abs(accelRMS - rms_pred);
            devStrain = abs(strain - 300) / 100;
            instantDamage = (devRMS/app.thresholds.rmsDiff + devStrain/app.thresholds.strainDrift) * 0.001;
            app.rulState.degradation = min(app.rulState.degradation + instantDamage, app.rulState.maxDegradation);
            rul = max(0, app.rulState.nominalLife * (1 - app.rulState.degradation/app.rulState.maxDegradation));

            % Store
            app.dataBuffer(app.k, :) = [strain, accelRMS, T, D];
            app.timeBuffer(app.k) = datetime('now');
            app.rulHistory(app.k) = rul;
            app.faultFlags(app.k) = isFault;

            % Update plots
            plot(app.RMSAxes, 1:app.k, app.dataBuffer(1:app.k,2), 'b', ...
                         1:app.k, app.linModel.intercept + app.linModel.slopeT*app.dataBuffer(1:app.k,3) + ...
                                  app.linModel.slopeD*app.dataBuffer(1:app.k,4), 'r--');
            plot(app.RULAxes, 1:app.k, app.rulHistory(1:app.k), 'k', 'LineWidth', 1.5);

            % Log
            msg = sprintf('%s | RMS=%.3f | Strain=%.1f | RUL=%.1f | Fault=%d', ...
                datestr(datetime('now'),'HH:MM:SS'), accelRMS, strain, rul, isFault);
            app.LogText.Value = [app.LogText.Value; msg];
            if isFault
                app.LogText.Value = [app.LogText.Value; "⚠️ ALERT: Fault detected!"];
            end

            % ThingSpeak (if enabled)
            if app.ThingSpeakCheckBox.Value
                apiKey = app.APIKeyEdit.Value;
                chanID = app.ChannelIDEdit.Value;
                if ~isempty(apiKey) && chanID > 0
                    sendToThingSpeak(apiKey, chanID, [strain, accelRMS, T, D, rul, isFault]);
                end
            end
        end

        % Stop Button
        function StopButtonPushed(app, ~)
            if isvalid(app.monitoringTimer)
                stop(app.monitoringTimer);
            end
        end

        % Cleanup and generate PDF
        function cleanupAndGenerateReport(app, ~, ~)
            app.StartButton.Enable = 'on';
            app.StopButton.Enable = 'off';
            app.StatusLabel.Text = 'Status: Generating Report...';
            drawnow;

            % Save data
            Tdata = table(app.timeBuffer(1:app.k), ...
                app.dataBuffer(1:app.k,1), app.dataBuffer(1:app.k,2), ...
                app.dataBuffer(1:app.k,3), app.dataBuffer(1:app.k,4), ...
                app.rulHistory(1:app.k), app.faultFlags(1:app.k), ...
                'VariableNames',{'Timestamp','Strain','Accel_RMS','Temp_C','Dust_mg_m3','RUL_hours','Fault_Flag'});
            writetable(Tdata, 'monitoring_data_gui.csv');

            % Generate PDF
            app.lastPDFPath = generatePDFReport(Tdata, app.rulHistory(app.k), sum(app.faultFlags(1:app.k)));
            app.StatusLabel.Text = 'Status: Report Generated';
            app.LogText.Value = [app.LogText.Value; "✅ Report saved: " + app.lastPDFPath];

            % Save model
            save('monitoring_model_gui.mat', 'app');
        end

        % Open PDF Button
        function OpenPDFButtonPushed(app, ~)
            if ~isempty(app.lastPDFPath) && exist(app.lastPDFPath, 'file')
                open(app.lastPDFPath);
            else
                uialert(app.UIFigure, 'No report available.', 'Error');
            end
        end

    end

    % Public methods
    methods (Access = public)

        % Constructor
        function app = EngineMonitorApp
            % Create and configure components
            createComponents(app);
            app.startupFcn();
        end

    end

end