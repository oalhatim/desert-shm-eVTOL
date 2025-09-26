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

function sendToThingSpeak(apiKey, channelID, values)
    url = sprintf('https://api.thingspeak.com/update?api_key=%s', apiKey);
    data = sprintf('&field1=%.3f&field2=%.3f&field3=%.2f&field4=%.2f&field5=%.1f&field6=%d', ...
        values(1), values(2), values(3), values(4), values(5), values(6));
    try
        websave(url + data, '');
        pause(0.3);
    catch
        % silent
    end
end