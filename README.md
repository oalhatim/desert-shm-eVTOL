[README.txt](https://github.com/user-attachments/files/22551394/README.txt)
MATLAB Monitoring System for Engine Mounts
==========================================

A complete MATLAB-based real-time monitoring system for assessing the health of engine mount connections in electric air taxis operating under desert conditions. This project integrates sensor data acquisition, signal processing, fault detection, RUL estimation, and environmental impact modeling.

FEATURES
--------
- Simulated or real-time sensors: strain, acceleration (RMS), temperature, and dust
- Linear modeling: Predicts RMS from temperature and dust with uncertainty estimation
- Z-score-based fault detection
- Remaining Useful Life (RUL) estimation (via regression model)
- Uncertainty quantification and logging
- App Designer GUI for visualization
- CSV data logging
- Modular design ready for integration with DAQ hardware

FILE STRUCTURE
--------------
/MATLAB-MonitoringSystem
  ├── monitoring_system_full.m        --> One-file simulation runner
  ├── MonitoringSystem.m              --> Core system class
  ├── trainRULmodel.m                 --> Train RUL model (e.g., SVM)
  ├── run_main.m                      --> Main script to run the system
  ├── /sensors/                       --> Simulated sensor classes
  │    ├── ThermocoupleSensor.m
  │    ├── AccelerometerSensor.m
  │    └── DustSensor.m
  ├── /app/
  │    └── MonitoringApp.mlapp        --> Optional App Designer GUI
  └── /data/                          --> Folder for logged CSV files

HOW TO USE
----------
1. Open MATLAB.
2. Run: monitoring_system_full
   - This starts the simulation-based system.
3. Or run: run_main
   - Uses modular class-based implementation.
4. To visualize via GUI, open 'MonitoringApp.mlapp' in App Designer.
5. To use real sensors, replace the .read() functions in the sensor classes with DAQ code.

REQUIREMENTS
------------
- MATLAB R2023 or newer recommended
- Optional Toolboxes:
  - Data Acquisition Toolbox
  - Predictive Maintenance Toolbox

OUTPUT FILES
------------
- monitoring_data.csv : Time-stamped sensor readings
- uncertainty_data.csv : Logged uncertainty estimates for predictions

LICENSE
-------
Future Mobility Institute, King Abdulaziz City for Science and Technology (KACST) License

CREDITS
-------
Developed for real-time structural health monitoring research.
Inspired by the publication: 
"An Integrated Sensor and MATLAB Framework for Real-Time Monitoring of Engine Mount Connections in Desert-Operated Air Taxis"
