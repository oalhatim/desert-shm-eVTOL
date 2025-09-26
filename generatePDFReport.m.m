function pdfPath = generatePDFReport(dataTable, finalRUL, totalFaults)
    fig = figure('Visible', 'off', 'Position', [100, 100, 800, 600]);
    t = tiledlayout(2, 2, 'Padding', 'compact', 'TileSpacing', 'compact');

    % Plot 1: RMS
    nexttile;
    plot(dataTable.Accel_RMS, 'b', 'LineWidth', 1.2); hold on;
    plot(dataTable.Temp_C * 0 + mean(dataTable.Accel_RMS), 'r--');
    title('Acceleration RMS'); ylabel('m/s^2'); grid on;

    % Plot 2: RUL
    nexttile;
    plot(dataTable.RUL_hours, 'k', 'LineWidth', 1.5);
    yline(50, 'r--'); title('Remaining Useful Life'); ylabel('Hours'); grid on;

    % Plot 3: Strain
    nexttile;
    plot(dataTable.Strain, 'm'); title('Strain'); ylabel('\mum/m'); grid on;

    % Plot 4: Summary Table
    nexttile;
    summaryData = {
        'Final RUL (hours)', sprintf('%.1f', finalRUL);
        'Total Faults', sprintf('%d', totalFaults);
        'Monitoring Duration', sprintf('%d samples', height(dataTable));
        'Status', ternary(finalRUL < 50, '⚠️ Requires Maintenance', '✅ Normal')
    };
    tt = uitable('Data', summaryData, 'ColumnName', {'Metric', 'Value'}, ...
        'Position', [20 50 200 120]);
    title('Summary');

    % Save as PDF
    datetimeStr = datestr(now, 'yyyymmdd_HHMMSS');
    pdfPath = ['EngineMonitor_Report_' datetimeStr '.pdf'];
    print(fig, pdfPath, '-dpdf');
    close(fig);
end

% Helper: ternary operator
function out = ternary(condition, trueVal, falseVal)
    if condition, out = trueVal; else, out = falseVal; end
end