require 'chronic'

module ForecastIo
  module IrcHandlers
    #-# Handlers
    def handle_irc_forecast(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:current_weather])
      response.reply location.location_name + ' ' + forecast_text(forecast)
    end

    def handle_irc_ansirain(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_next_hour])
      response.reply location.location_name + ' ' + ansi_rain_forecast(forecast)
    end

    def handle_irc_ascii_rain(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly, :forecast_daily, :current_weather, :trend_comparison, :weather_alerts, :forecast_next_hour])
      response.reply location.location_name + ' ' + ascii_rain_forecast(forecast)
    end

    def handle_irc_nextrain(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      (rain_time, type) = next_rain_forecast(forecast)

      response.reply "In #{location.location_name} the next rain is forecast #{rain_time}"
    end

    def handle_irc_all_the_things(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly, :forecast_next_hour])
      response.reply location.location_name + ' ' + forecast_text(forecast)
      response.reply location.location_name + ' ' + ansi_rain_forecast(forecast)
      response.reply location.location_name + ' ' + ansi_rain_intensity_forecast(forecast)
      response.reply location.location_name + ' ' + ansi_temp_forecast(forecast)
      response.reply location.location_name + ' ' + ansi_wind_direction_forecast(forecast)
      response.reply location.location_name + ' ' + do_the_sun_thing(forecast, ansi_chars)
      response.reply location.location_name + ' ' + do_the_cloud_thing(forecast, ansi_chars)
      response.reply location.location_name + ' ' + do_the_daily_rain_thing(forecast)
      response.reply location.location_name + ' ' + do_the_humidity_thing(forecast, ansi_chars, 'humidity')
    end

    def handle_irc_all_rain(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_next_hour, :forecast_hourly, :forecast_daily])
      response.reply location.location_name + ' ' + ansi_rain_forecast(forecast)
      response.reply location.location_name + ' ' + ansi_rain_intensity_forecast(forecast)
      response.reply location.location_name + ' ' + do_the_daily_rain_thing(forecast)
      response.reply location.location_name + ' ' + do_the_daily_rain_thing(forecast, 24)
    end

    def handle_irc_ansirain_intensity(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_next_hour])
      response.reply location.location_name + ' ' + ansi_rain_intensity_forecast(forecast)
    end

    def handle_irc_ansitemp(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly])

      response.reply location.location_name + ' ' + ansi_temp_forecast(forecast)
    end

    def handle_irc_ansitempapparent(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly])

      response.reply location.location_name + ' ' + ansi_temp_apparent_forecast(forecast)
    end

    def handle_irc_ansiwindchill(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + ansi_windchill_forecast(forecast)
    end

    def handle_irc_ieeetemp(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly])
      @scale = 'k'
      response.reply location.location_name + ' ' + ansi_temp_forecast(forecast)
    end

    def handle_irc_ascii_temp(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly])
      response.reply location.location_name + ' ' + ascii_temp_forecast(forecast)
    end

    def handle_irc_daily_temp(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_daily])
      response.reply location.location_name + ' ' + ansi_temp_forecast(forecast, 48)
    end

    def handle_irc_conditions(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly])
      response.reply location.location_name + ' ' + conditions(forecast)
    end

    def handle_irc_ansiwind(response)
      # response.reply "Sorry, darksky's api lies about wind now.  Try the main interface at https://darksky.net"
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + ansi_wind_direction_forecast(forecast)
    end

    def handle_irc_ascii_wind(response)
      # response.reply "Sorry, darksky's api lies about wind now.  Try the main interface at https://darksky.net"
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + ascii_wind_direction_forecast(forecast)
    end

    def handle_irc_alerts(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      alerts = get_alerts(forecast)
      alerts.each do |alert|
        response.reply alert
      end
    end

    def handle_irc_ansisun(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_sun_thing(forecast, ansi_chars)
    end

    def handle_irc_dailysun(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_daily_sun_thing(forecast, ansi_chars)
    end

    def handle_irc_asciisun(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_sun_thing(forecast, ascii_chars)
    end

    def handle_irc_ansicloud(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_cloud_thing(forecast, ansi_chars)
    end

    def handle_irc_asciicloud(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_cloud_thing(forecast, ascii_chars)
    end

    def handle_irc_ansifog(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_fog_thing(forecast, ansi_chars)
    end

    def handle_irc_asciifog(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_fog_thing(forecast, ascii_chars)
    end

    def handle_irc_seven_day(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_seven_day_thing(forecast)
    end

    def handle_irc_daily_rain(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_daily_rain_thing(forecast)
    end

    def handle_irc_day_rain(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_daily_rain_thing(forecast, 24)
    end

    def handle_irc_seven_day_rain(response)
      location = geo_lookup(response.user, response.match_data[1])
      # Not present in weatherkit rest
      # forecast = get_weatherkit_results(response.user, location, [:forecast_daily])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_seven_day_rain_thing(forecast)
    end

    def handle_irc_daily_wind(response)
      # response.reply "Sorry, darksky's api lies about wind now.  Try the main interface at https://darksky.net"
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_daily_wind_thing(forecast)
    end

    def handle_irc_daily_humidity(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_daily_humidity_thing(forecast)
    end

    def handle_irc_ansi_humidity(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' 48hr humidity ' + ansi_humidity_forecast(forecast)
    end

    def handle_irc_ansiozone(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_ozone_thing(forecast)
    end

    def handle_irc_ansi_pressure(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_pressure_thing(forecast)
    end

    def handle_irc_daily_pressure(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' ' + do_the_daily_pressure_thing(forecast)
    end

    def handle_irc_set_scale(response)
      key = response.user.name + '-scale'
      user_requested_scale = response.match_data[1].to_s.downcase
      reply = check_and_set_scale(key, user_requested_scale)
      response.reply reply
    end

    def handle_irc_set_windows(response)
      user_requested_windows = response.match_data[1].to_s.downcase
      reply = check_and_set_windows(response.user, user_requested_windows)
      response.reply reply
    end

    def handle_irc_sunrise(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' sunrise: ' + do_the_sunrise_thing(forecast)
    end

    def handle_irc_sunset(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      response.reply location.location_name + ' sunset: ' + do_the_sunset_thing(forecast)
    end

    def handle_irc_neareststorm(response)
      # Not present in WeatherKit; nearest-storm distance/bearing is a Dark Sky-only field.
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      nearest_storm_distance, nearest_storm_bearing = do_the_nearest_storm_thing(forecast)

      if nearest_storm_distance == 0
        response.reply "You're in it!"
      else
        response.reply "The nearest storm is #{get_distance(nearest_storm_distance, get_scale(response.user))} to the #{get_cardinal_direction_from_bearing(nearest_storm_bearing)} of you."
      end

    end

    def handle_irc_tomorrow(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_daily])
      tomorrow_will_be = do_the_tomorrow_thing(forecast)
      tomorrow_max = JSON.parse(forecast.raw.body)['forecastDaily']['days'][1]['temperatureMax']
      hot = temp_suffix(tomorrow_max)
      Lita.logger.info "Response: Tomorrow will be #{tomorrow_will_be} today."
      response.reply "Tomorrow will be #{tomorrow_will_be} today#{hot} in #{location.location_name}."
    end

    def handle_irc_today(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      yesterday_max = get_historical_daily_max(location, Date.today.prev_day)
      today_will_be = do_the_today_thing(forecast, yesterday_max)
      today_max = forecast['daily']['data'][0]['temperatureMax']
      hot = temp_suffix(today_max)
      Lita.logger.info "Response: Today will be #{today_will_be} yesterday."
      response.reply "Today will be #{today_will_be} yesterday#{hot} in #{location.location_name}."
    end

    def handle_irc_chronicles(response)
      input = response.match_data[1].to_s.strip

      if input.empty?
        response.reply 'Give me a date! e.g. "!chronicles yesterday" or "!chronicles june 1st in Salem, OR".'
        return
      end

      if (m = input.match(/\Arain(?:\s+(?:in\s+)?(.+))?\z/i))
        location = geo_lookup(response.user, m[1])
        response.reply location.location_name + ' ' + do_the_past_rain_thing(get_historical_rain(location))
        return
      end

      if (m = input.match(/\A(.+)\s+in\s+(.+)\z/i))
        date_str, location_str = m[1], m[2]
      else
        date_str, location_str = input, nil
      end

      parsed = Chronic.parse(date_str, guess: :begin, context: :past)
      if parsed.nil?
        response.reply "I couldn't figure out what date '#{date_str}' refers to."
        return
      end

      date = parsed.to_date
      if date > Date.today
        response.reply "I can only look into the past, not the future."
        return
      end

      location = geo_lookup(response.user, location_str)
      get_scale(response.user)
      summary = get_historical_daily_summary(location, date)

      response.reply "On #{date.strftime('%Y-%m-%d')}, #{location.location_name} saw a high of " \
        "#{get_temperature(summary[:max])}, a low of #{get_temperature(summary[:min])}, " \
        "and #{get_accumulation(summary[:precipitation])} of rain."
    end

    def handle_irc_windows(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_weatherkit_results(response.user, location, [:forecast_hourly])
      windows_time = do_the_windows_thing(forecast, response)
      response.reply "#{windows_time}"
    end

    def handle_http_windows(request, response)
      uri = config.api_uri + config.api_key + '/' + '45.535,-122.631'
      forecast = gimme_some_weather uri
      windows_data = do_the_windows_data_thing(forecast)
      response.write windows_data.to_json
    end

    def handle_http_aqi(request, response)
      Lita.logger.debug request.env['QUERY_STRING']
      # aqi = get_aqi_data(response)
      # stats = process_aqi_data(aqi, response)
      query = Rack::Utils.parse_nested_query request.env['QUERY_STRING']
      Lita.logger.debug query
      robot = request.env['lita.robot']
      source = Lita::Source.new(user: nil, room: '#booberries')

      robot.send_messages(source, query.inspect)
      # response.write stats[:v]
    end

    def handle_irc_uvindex(response)
      location = geo_lookup(response.user, response.match_data[1])
      forecast = get_forecast_io_results(response.user, location)
      str = do_the_uvindex_thing(forecast)
      response.reply "UV Index for #{location.location_name} #{str} [48h forecast]"
    end

    def handle_ansi_when(response)
      location = geo_lookup(response.user, '')
      forecast = get_forecast_io_results(response.user, location)
      time, temp = do_the_ansiwhen_thing(forecast, response.matches[0][0])

      if time.nil?
        response.reply "It will never be #{response.matches[0][0]}F, I hope.  Max temp today is #{temp}."
      else
        response.reply "It will be #{temp}F at #{time} in #{location.location_name}"
      end
    end

    def handle_ansi_hot(response)
      location = geo_lookup(response.user, '')
      forecast = get_forecast_io_results(response.user, location)
      if forecast['currently']['temperature'].to_i > 30
        response.reply "Yep."
      else
        response.reply "Nope."
      end
    end

    def handle_http_cat(response)
      codes = {'100': 'Continue',
      '101': 'Switching Protocols',
      '102': 'Processing (WebDAV)',
      '200': 'OK',
      '201': 'Created',
      '202': 'Accepted',
      '203': 'Non-Authoritative Information',
      '204': 'No Content',
      '205': 'Reset Content',
      '206': 'Partial Content',
      '207': 'Multi-Status (WebDAV)',
      '208': 'Already Reported (WebDAV)',
      '226': 'IM Used',
      '300': 'Multiple Choices',
      '301': 'Moved Permanently',
      '302': 'Found',
      '303': 'See Other',
      '304': 'Not Modified',
      '305': 'Use Proxy',
      '306': '(Unused)',
      '307': 'Temporary Redirect',
      '308': 'Permanent Redirect (experimental)',
      '400': 'Bad Request',
      '401': 'Unauthorized',
      '402': 'Payment Required',
      '403': 'Forbidden',
      '404': 'Not Found',
      '405': 'Method Not Allowed',
      '406': 'Not Acceptable',
      '407': 'Proxy Authentication Required',
      '408': 'Request Timeout',
      '409': 'Conflict',
      '410': 'Gone',
      '411': 'Length Required',
      '412': 'Precondition Failed',
      '413': 'Request Entity Too Large',
      '414': 'Request-URI Too Long',
      '415': 'Unsupported Media Type',
      '416': 'Requested Range Not Satisfiable',
      '417': 'Expectation Failed',
      '418': 'I\'m a teapot (RFC 2324)',
      '420': 'Enhance Your Calm (Twitter)',
      '422': 'Unprocessable Entity (WebDAV)',
      '423': 'Locked (WebDAV)',
      '424': 'Failed Dependency (WebDAV)',
      '425': 'Reserved for WebDAV',
      '426': 'Upgrade Required',
      '428': 'Precondition Required',
      '429': 'Too Many Requests',
      '431': 'Request Header Fields Too Large',
      '444': 'No Response (Nginx)',
      '449': 'Retry With (Microsoft)',
      '450': 'Blocked by Windows Parental Controls (Microsoft)',
      '451': 'Unavailable For Legal Reasons',
      '499': 'Client Closed Request (Nginx)',
      '500': 'Internal Server Error',
      '501': 'Not Implemented',
      '502': 'Bad Gateway',
      '503': 'Service Unavailable',
      '504': 'Gateway Timeout',
      '505': 'HTTP Version Not Supported',
      '506': 'Variant Also Negotiates (Experimental)',
      '507': 'Insufficient Storage (WebDAV)',
      '508': 'Loop Detected (WebDAV)',
      '509': 'Bandwidth Limit Exceeded (Apache)',
      '510': 'Not Extended',
      '511': 'Network Authentication Required',
      '598': 'Network read timeout error',
      '599': 'Network connect timeout error'}

      code = response.match_data[1]

      # if statement brought to you by the efforts of master hacker aaronpk
      response.reply "https://http.cat/#{code}.jpg #{codes[code.to_sym]}"  if codes[code.to_sym]
    end

    def handle_sandytraffic(response)
      response.reply("!sandytraffic #{response.matches[0][0]}")
    end

    def handle_ansi_aqi(response)
      aqi = get_aqi_data(response, config.purpleair_api_key)
      return if aqi.nil?

      stats = process_aqi_data(aqi, response)
      return if stats.nil?
      # "stats_b": {
      #   "pm2.5": 4.7,
      #   "pm2.5_10minute": 3.1,
      #   "pm2.5_30minute": 2.6,
      #   "pm2.5_60minute": 3.0,
      #   "pm2.5_6hour": 4.4,
      #   "pm2.5_24hour": 4.5,
      #   "pm2.5_1week": 9.7,
      #   "time_stamp": 1639529191
      # }
      aqis = [stats[:v6],
              stats[:v5],
              stats[:v4],
              stats[:v3],
              stats[:v2],
              stats[:v1],
              stats[:v]]

      reply = do_the_aqi_thing(aqis)
      response.reply "AQI report for #{aqi_source_label(aqi)}: PM2.5 #{reply} \x03#{colors[:grey]}(7 day average to 10 min average)\x03"
      # response.reply "\x03#{colors[color]}█\x03"

    end

    def handle_emoji_aqi(response)
      aqi = get_aqi_data(response, config.purpleair_api_key)
      return if aqi.nil?

      stats = process_aqi_data(aqi, response)
      return if stats.nil?

      aqis = [stats[:v6],
              stats[:v5],
              stats[:v4],
              stats[:v3],
              stats[:v2],
              stats[:v1],
              stats[:v]]

      reply = do_the_aqi_thing(aqis, aqi_emoji_chars)
      desc = 'averages from 7 days to the last 10 minutes'
      if config.colors
        response.reply "AQI report for #{aqi_source_label(aqi)}: PM2.5 #{reply} \x03#{colors[:grey]}(#{desc})\x03"
      else
        response.reply "AQI report for #{aqi_source_label(aqi)}: PM2.5 #{reply} (#{desc})\x03"
      end
      # response.reply "\x03#{colors[color]}█\x03"

    end

    def calc_aqi(pm25)
      pm25 = pm25.to_f

      # so bad.  Put a range in here willya
      if pm25 > 350.5
        aqi = weird_aqi_calc(pm25, 500, 401, 500, 350.5)
      elsif pm25 > 250.5
        aqi = weird_aqi_calc(pm25, 400, 301, 350.4, 250.5)
      elsif pm25 > 150.5
        aqi = weird_aqi_calc(pm25, 300, 201, 250.4, 150.5)
      elsif pm25 > 55.5
        aqi = weird_aqi_calc(pm25, 200, 151, 150.4, 55.5)
      elsif pm25 > 35.5
        aqi = weird_aqi_calc(pm25, 150, 101, 55.4, 35.5)
      elsif pm25 > 12.1
        aqi = weird_aqi_calc(pm25, 100, 51, 35.4, 12.1)
      elsif pm25 >= 0
        aqi = weird_aqi_calc(pm25, 50, 0, 12, 0)
      end
      Lita.logger.debug "pm2.5 #{pm25} aqi #{aqi}"
      aqi
    end
    # 45, 150, 101, 55.4, 35.5
    def weird_aqi_calc(cp, ih, il, bph, bpl)
      a = ih - il
      b = bph - bpl
      c = cp - bpl
      ((a/b) * c + il).round
    end
    # ((150-101)/(55.4-35.5))*(45-35.5))+101
    def handle_irc_ansiloc(response)
    end

    def handle_irc_ansitest(response)
      # Taste the rainbow!
      c = colors
      bnw_colors = ["\x03#{c[:white]}█",
                    "\x03#{c[:silver]}█",
                    "\x03#{c[:grey]}█",
                    "\x03#{c[:black]}█"]

      col_colors = ["\x03#{c[:blue]}█",
                    "\x03#{c[:royal]}█",
                    "\x03#{c[:teal]}█",
                    "\x03#{c[:aqua]}█",
                    "\x03#{c[:green]}█",
                    "\x03#{c[:lime]}█",
                    "\x03#{c[:yellow]}█",
                    "\x03#{c[:orange]}█",
                    "\x03#{c[:red]}█",
                    "\x03#{c[:brown]}█",
                    "\x03#{c[:pink]}█",
                    "\x03#{c[:purple]}█"]

      response.reply bnw_colors.join
      response.reply col_colors.join
    end

    def handle_8ball(response)
      response.reply MagicEightball.shake
    end

    def handle_nws_alerts(response)
      str = ''
      yep = false
      uri = "https://api.weather.gov/alerts/active?area=OR"
      Lita.logger.debug "URI: #{uri}"
      resp = RestClient.get uri,
              headers: {'User-Agent' => 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:135.0) Gecko/20100101 Firefox/135.0'}
      nws = JSON.parse resp
      nws['features'].each do |f|
        f['properties']['geocode']['UGC'].each do |ugc|
          if ugc == 'ORZ111'
            yep = true
            Lita.logger.debug f['properties']['areaDesc']
            Lita.logger.debug f['properties']['headline']
            Lita.logger.debug f['properties']['description']
            str += f['properties']['areaDesc']
            str += f['properties']['headline']
            str += f['properties']['description']
          end
        end
      end
      # Lita.logger.debug nws['features']
      str = "No NWS alerts for ORZ111 at this time." unless yep
      response.reply str
    end
  end
end
