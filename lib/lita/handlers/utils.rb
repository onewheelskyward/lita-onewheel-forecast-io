require 'geocoder'
require 'tenkit'
require 'time'

module ForecastIo
  module Utils
    REDIS_KEY = 'forecast_io'

    # Return an eightball response based on the current chance of rain.
    # If it is snowing, it is a hard no.
    def is_it_raining(response)
      reply_with_precip_eightball(response, 'rain')
    end

    # Return an eightball response based on the current chance of snow.
    # If it is raining, it is a hard no.
    def is_it_snowing(response)
      reply_with_precip_eightball(response, 'snow')
    end

    def reply_with_precip_eightball(response, precip_type)
      geocoded = geo_lookup response.user, response.match_data[1]
      forecast = get_weatherkit_results(response.user, geocoded, [:current_weather, :forecast_next_hour, :forecast_hourly])
      raw = JSON.parse(forecast.raw.body)

      eightball = get_eightball_response get_chance_of(precip_type, raw)
      response.reply "#{eightball}.  #{next_precip_summary(precip_type, raw)}"
    end

    def get_eightball_response(chance)
      if chance <= 0.2
        MagicEightball.reply :no
      elsif chance <= 0.7
        MagicEightball.reply :maybe
      else
        MagicEightball.reply :yes
      end
    end

    # Work out the current chance of the given precipitation type ('rain' or 'snow')
    # from a raw WeatherKit payload. WeatherKit's current conditions carry no
    # probability, only a condition code, so:
    #   1. If the condition code says precipitation is falling right now, it is a
    #      certainty for that type and a hard no for the other.
    #   2. Otherwise use the first minute of the next-hour forecast.
    #   3. Failing that, use the first hour of the hourly forecast.
    # Any chance attributed to the other precipitation type counts as zero.
    def get_chance_of(precip_type, raw)
      current_types = precip_types_for(raw.dig('currentWeather', 'conditionCode'))
      return (current_types.include?(precip_type) ? 1.0 : 0.0) unless current_types.empty?

      minute = raw.dig('forecastNextHour', 'minutes')&.first
      if minute
        summary_condition = raw.dig('forecastNextHour', 'summary')&.first&.dig('condition')
        return chance_for_type(precip_type, minute, minute['precipitationType'] || summary_condition)
      end

      hour = raw.dig('forecastHourly', 'hours')&.first
      return chance_for_type(precip_type, hour, hour['precipitationType']) if hour

      0.0
    end

    def chance_for_type(precip_type, datum, reported_type)
      chance = datum['precipitationChance'].to_f
      return 0.0 if chance <= 0

      types = precip_types_for(reported_type)
      # An unspecified type with a non-zero chance is treated as rain, the common case.
      types = ['rain'] if types.empty?
      types.include?(precip_type) ? chance : 0.0
    end

    # Map a WeatherKit conditionCode (e.g. "HeavyRain", "SnowShowers", "MixedRainAndSnow")
    # or precipitationType (e.g. "rain", "snow", "sleet", "mixed", "precipitation")
    # to the precipitation types it implies. Returns [] for anything dry.
    def precip_types_for(code)
      code = code.to_s.downcase
      types = []
      types << 'rain' if code.match?(/rain|drizzle|thunderstorm|precipitation/) ||
                         (code.include?('shower') && !code.include?('snow'))
      types << 'snow' if code.match?(/snow|flurries|blizzard|sleet/)
      types |= %w[rain snow] if code == 'mixed'
      types
    end

    # Probability at or above which precipitation counts as "happening", matching !nextrain.
    PRECIP_CHANCE_THRESHOLD = 0.2

    # Describe when the given precipitation type next starts, or, if it is
    # already falling, when it ends. Uses next-hour minutes when WeatherKit
    # provides them and the hourly forecast otherwise.
    def next_precip_summary(precip_type, raw)
      now = Time.now
      label = precip_type.capitalize
      minutes = raw.dig('forecastNextHour', 'minutes') || []
      hours = raw.dig('forecastHourly', 'hours') || []
      summary_type = raw.dig('forecastNextHour', 'summary')&.first&.dig('condition')

      # Minute-by-minute: find the first wet minute, then the first dry one after it.
      start_idx = minutes.index { |m| precip_datum_matches?(precip_type, m, summary_type) }
      if start_idx
        block = minutes[start_idx..]
        end_offset = block.index { |m| m['precipitationChance'].to_f < PRECIP_CHANCE_THRESHOLD }
        block = block[0...end_offset] if end_offset

        start_in = units_until(block.first, now, 60)
        lead = start_in <= 0 ? "#{label} for now" : "#{label} expected in #{pluralize(start_in, 'minute')}"
        tail = end_offset ? ending_phrase(units_until(minutes[start_idx + end_offset], now, 60), 'minute') : 'ending in a long while.'
        intensity = block.map { |m| m['precipitationIntensity'].to_f }.max
        return "#{lead}, #{tail}  Max intensity is #{get_intensity_str(intensity)}."
      end

      # Hourly: is it falling now (per current conditions, or a wet hour already underway)?
      hour_idx = hours.index { |h| precip_datum_matches?(precip_type, h, nil) }
      falling_now = precip_types_for(raw.dig('currentWeather', 'conditionCode')).include?(precip_type) ||
                    (hour_idx && units_until(hours[hour_idx], now, 3600) <= 0)

      if falling_now
        end_idx = hours.index { |h| h['precipitationChance'].to_f < PRECIP_CHANCE_THRESHOLD }
        tail = end_idx ? ending_phrase(units_until(hours[end_idx], now, 3600), 'hour') : 'ending in a long while.'
        return "#{label} for now, #{tail}"
      end

      if hour_idx
        wait = units_until(hours[hour_idx], now, 3600)
        duration = hours[hour_idx..].index { |h| h['precipitationChance'].to_f < PRECIP_CHANCE_THRESHOLD }
        lasting = duration ? ", lasting about #{pluralize(duration, 'hour')}" : ''
        return "#{label} expected in about #{hours_or_days(wait)}#{lasting}."
      end

      hours.empty? ? "No #{precip_type} in the forecast." : "No #{precip_type} expected in the next #{pluralize(hours.length, 'hour')}."
    end

    def precip_datum_matches?(precip_type, datum, fallback_type)
      chance_for_type(precip_type, datum, datum['precipitationType'] || fallback_type) >= PRECIP_CHANCE_THRESHOLD
    end

    # Whole units (minutes or hours) from now until a minute's startTime / an hour's forecastStart.
    def units_until(datum, now, seconds_per_unit)
      iso = datum['startTime'] || datum['forecastStart']
      return 0 if iso.nil?
      ((Time.iso8601(iso) - now) / seconds_per_unit).round
    end

    def ending_phrase(units, unit)
      units <= 0 ? 'ending soon.' : "ending in about #{pluralize(units, unit)}."
    end

    def hours_or_days(hours)
      hours >= 48 ? pluralize((hours / 24.0).round, 'day') : pluralize(hours, 'hour')
    end

    def pluralize(count, unit)
      "#{count} #{count == 1 ? unit : unit + 's'}"
    end

    # Geographical stuffs
    # Now with moar caching!
    def optimistic_geo_wrapper(query, geocoder_key)
      Lita.logger.debug "Optimistically geo wrapping #{query}!"
      ::Geocoder.configure(
          :api_key => geocoder_key
      )
      geocoded = nil

      result = ::Geocoder.search(query)
      Lita.logger.debug "Geocoder result: '#{result.inspect}'"
      if result[0]
        geocoded = result[0].data
      end
      geocoded
    end

    # Perform a geocoder lookup based on a) the query or b) the user's serialized state.
    # If neither of those exist, default to config location.
    def geo_lookup(user, query, persist = true)
      Lita.logger.debug "Performing geolookup for '#{user.name}' for '#{query}'"

      geocoded = nil

      # I don't know why it thinks 97222 is in france
      # if !query.nil? and query.length == 5 and query.to_i >= 10000 and query.to_i <= 99999
      #   Lita.logger.debug "Post-pending usa to #{query}"
      #   query += ', usa'
      # end

      if query.nil? or query.empty?
        Lita.logger.debug "No query specified, pulling from redis '#{REDIS_KEY}', '#{user.name}'"
        serialized_geocoded = redis.hget(REDIS_KEY, user.name)
        unless serialized_geocoded == 'null' or serialized_geocoded.nil?
          if serialized_geocoded[/^http/]
            query = serialized_geocoded
          else
            geocoded = JSON.parse(serialized_geocoded)
            if geocoded['latitude'].nil?
              geocoded = nil
            end
          end

          Lita.logger.debug "Cached location: #{geocoded.inspect}"
        end
      end

      query = (query.nil?)? config.default_location.to_s : query
      Lita.logger.debug "q & g #{query.inspect} #{geocoded.inspect}"

      if query[/^http/] or (!geocoded.nil? and geocoded.key? 'geo') # For now this is aaronpk's loc
        Lita.logger.debug "Getting location from #{query}"
        resp = JSON.parse(RestClient.get query)

        locality = ''
        if resp['geo']
          locality = resp['geo']['locality']
        end

        geocoded = optimistic_geo_wrapper locality, config.geocoder_key

        # loc = Location.new(
        #     locality,
        #     resp['location']['latitude'],
        #     resp['location']['longitude']
        # )

        if persist
          redis.hset(REDIS_KEY, user, query)
        end

      else

        unless geocoded
          if query.empty?
            query = 'Portland,or'
          end

          uri = "https://atlas.p3k.io/api/geocode?input=#{URI.encode_www_form_component query}"
          Lita.logger.debug "Redis hget failed, performing lookup for #{query} on #{uri}"
          # geocoded = optimistic_geo_wrapper query, config.geocoder_key
          # Catch network errors here
          begin
            geocoded = JSON.parse RestClient.get(uri)
          rescue RuntimeError => e
            puts e
          end

          Lita.logger.debug "Geolocation found.  '#{geocoded.inspect}' failed, performing lookup"
          if persist
            redis.hset(REDIS_KEY, user.name, geocoded.to_json)
          end
        end
      end

      Lita.logger.debug "best_name: #{geocoded['best_name']}"
      Lita.logger.debug "display_name: #{geocoded['display_name']}"
      Lita.logger.debug "formatted_address: #{geocoded['formatted_address']}"
      if geocoded['full_name']
        loc = Location.new(
            geocoded['full_name'],
            geocoded['latitude'],
            geocoded['longitude'])
      elsif geocoded['lon']
        loc = Location.new(
            "#{geocoded['address']['city']}, #{geocoded['address']['state']}",
            geocoded['lat'],
            geocoded['lon'])
      else
        loc = Location.new(
            geocoded['formatted_address'],
            geocoded['geometry']['location']['lat'],
            geocoded['geometry']['location']['lng'])
      end

      Lita.logger.debug "geocoded: '#{geocoded}'"
      Lita.logger.debug "loc: '#{loc}'"

      loc
    end

    # Wrapped for testing.
    def gimme_some_weather(url)
      response = RestClient.get(url)
      if response.code == '502'
        Lita.logger.error "502 received from #{url}"
        # retry
        response = RestClient.get(url)
        Lita.logger.debug "New resp code: #{response.code}"
      end
      JSON.parse(response.to_str)
    end

    # def set_scale(user)
    #   key = user.name + '-scale'
    #   Lita.logger.debug "set_scale key: #{key}"
    #   if scale = redis.hget(REDIS_KEY, key)
    #     Lita.logger.debug "set_scale retrieved scale: #{scale}"
    #     @scale = scale
    #   end
    # end

    def get_scale(user)
      key = user.name + '-scale'
      Lita.logger.debug "get_scale key: #{key}"
      scale = redis.hget(REDIS_KEY, key)
      Lita.logger.debug "get_scale retrieved scale: #{scale}"
      if scale.nil?
        scale = 'f'
      end
      Lita.logger.debug "set_scale setting @scale to: #{scale}"
      @scale = scale
      scale
    end

    def get_windows(user)
      key = user.name + '-windows'
      Lita.logger.debug "Getting windows key #{key}"
      windows = redis.hget(REDIS_KEY, key)
      if windows.nil?
        Lita.logger.debug "Nil found, setting to 25"
        windows = 25
      end
      windows
    end

    def check_and_set_scale(key, user_requested_scale)
      persisted_scale = redis.hget(REDIS_KEY, key)

      if %w(c f k).include? user_requested_scale
        scale_to_set = user_requested_scale
      else
        # Toggle mode
        scale_to_set = get_other_scale(persisted_scale)
      end

      if persisted_scale == scale_to_set
        reply = "Scale is already set to #{scale_to_set}!"
      else
        redis.hset(REDIS_KEY, key, scale_to_set)
        reply = "Scale set to #{scale_to_set}"
      end

      reply
    end

    def check_and_set_windows(user, user_requested_windows)
      key = user.name + '-windows'
      Lita.logger.debug "Key set to #{key}"

      Lita.logger.debug "Checking redis for #{REDIS_KEY}, #{key}"
      persisted_windows = redis.hget(REDIS_KEY, key)

      if user_requested_windows.to_f > -40 and user_requested_windows.to_f < 100
        windows_to_set = user_requested_windows
      else
        # Toggle mode
        return "Nope."
      end
      scale = get_scale user

      if scale.downcase == 'f'
        windows_to_set = f_to_c windows_to_set
      end

      if persisted_windows == windows_to_set
        reply = "Windows are already set to #{get_temperature windows_to_set, scale}!"
      else
        redis.hset(REDIS_KEY, key, windows_to_set)
        reply = "Windows open temp set to #{get_temperature windows_to_set, scale}"
      end

      reply
    end


    def get_historical_daily_max(location, date)
      date_str = date.strftime('%Y-%m-%d')
      uri = "https://archive-api.open-meteo.com/v1/archive" \
            "?latitude=#{location.latitude}&longitude=#{location.longitude}" \
            "&start_date=#{date_str}&end_date=#{date_str}" \
            "&daily=temperature_2m_max&timezone=auto"
      Lita.logger.debug "Requesting historical data from: #{uri}"
      response = JSON.parse(RestClient.get(uri))
      response['daily']['temperature_2m_max'][0]
    end

    # High, low, and rainfall total for a single date, used by !chronicles.
    def get_historical_daily_summary(location, date)
      date_str = date.strftime('%Y-%m-%d')
      uri = "https://archive-api.open-meteo.com/v1/archive" \
            "?latitude=#{location.latitude}&longitude=#{location.longitude}" \
            "&start_date=#{date_str}&end_date=#{date_str}" \
            "&daily=temperature_2m_max,temperature_2m_min,precipitation_sum&timezone=auto"
      Lita.logger.debug "Requesting historical data from: #{uri}"
      daily = JSON.parse(RestClient.get(uri))['daily']
      {
        max: daily['temperature_2m_max'][0],
        min: daily['temperature_2m_min'][0],
        precipitation: daily['precipitation_sum'][0]
      }
    end

    # Rainfall totals for the last full days, ending yesterday, used by !chronicles rain.
    # A day the archive hasn't filled in yet has a nil precipitation.
    def get_historical_rain(location, days = 7)
      uri = "https://archive-api.open-meteo.com/v1/archive" \
            "?latitude=#{location.latitude}&longitude=#{location.longitude}" \
            "&start_date=#{(Date.today - days).strftime('%Y-%m-%d')}&end_date=#{Date.today.prev_day.strftime('%Y-%m-%d')}" \
            "&daily=precipitation_sum&timezone=auto"
      Lita.logger.debug "Requesting historical data from: #{uri}"
      daily = JSON.parse(RestClient.get(uri))['daily']
      daily['time'].zip(daily['precipitation_sum']).map do |date, precipitation|
        { date: Date.parse(date), precipitation: precipitation }
      end
    end

    # Time should be in the format specified here (subset of 8601)
    # https://developer.forecast.io/docs/v2#time_call
    def get_forecast_io_results(user, location, time = nil)
      if ! config.api_uri or ! config.api_key
        Lita.logger.error "Configuration missing!  '#{config.api_uri}' '#{config.api_key}'"
        raise StandardError.new('Configuration missing!')
      end
      uri = config.api_uri + config.api_key + '/' + "#{location.latitude},#{location.longitude}"
      if time
        uri += ",#{time}"
      end

      uri += "?units=si"

      Lita.logger.debug "Requesting forcast data from: #{uri}"
      get_scale(user)
      gimme_some_weather uri
    end

    def get_weatherkit_results(user, location, datasets, time = nil)
      # DATA_SETS = {
      #   current_weather: 'currentWeather',
      #   forecast_daily: 'forecastDaily',
      #   forecast_hourly: 'forecastHourly',
      #   trend_comparison: 'trendComparison',
      #   weather_alerts: 'weatherAlerts',
      #   forecast_next_hour: 'forecastNextHour'
      # }.freeze

      # if ! config.wk_key_id     or
      #    ! config.wk_team_id    or
      #    ! config.wk_app_id     or
      #    ! config.wk_service_id or
      #    ! config.wk_key        or
      #
      #   Lita.logger.error "Configuration missing!  #{config.wk_key_id} #{config.wk_team_id} #{config.wk_app_id} #{config.wk_service_id} #{config.wk_key}"
      #   raise StandardError.new('Configuration missing!')
      # end

      Lita.logger.debug "Requesting forcast data from: weatherkit"
      get_scale(user)
      # gimme_some_weather uri

      Tenkit.configure do |c|
        c.team_id = config.wk_team_id
        c.service_id = config.wk_service_id
        c.key_id = config.wk_key_id
        c.key = config.wk_key
      end

      client = Tenkit::Client.new

      forecast = client.weather(
        location.latitude,
        location.longitude,
        data_sets: datasets
      )
      return forecast
    end

    def handle_geo_lookup(response)
      location = geo_lookup(response.user, response.match_data[1], persist = false)
      response.reply "#{location.latitude}, #{location.longitude}"
    end

    def forecast_text(forecast)
      # Look at comparison payload
      forecast_str = "weather is currently #{get_temperature forecast.weather.current_weather.temperature} " +
          "and [nope].  Winds out of the #{get_cardinal_direction_from_bearing forecast.weather.current_weather.wind_direction} at #{get_speed(forecast.weather.current_weather.wind_speed)}. "
      # #{forecast['currently']['summary'].downcase}
      # if forecast.weather.forecast_next_hour
        # Nope again
        # minute_forecast = forecast.weather.forecast_next_hour['summary'].to_s.downcase.chop
        # forecast_str += "It will be #{minute_forecast}, and #{forecast['hourly']['summary'].to_s.downcase.chop}.  "
      # end

      # Nozone
      # forecast_str += "There are also #{forecast['currently']['ozone'].to_s} ozones."
    end

    def fix_time(unixtime, data_offset)
      unixtime - determine_time_offset(data_offset)
    end

    def determine_time_offset(data_offset)
      system_offset_seconds = Time.now.utc_offset
      data_offset_seconds = data_offset * 60 * 60
      system_offset_seconds - data_offset_seconds
    end

    # Utility functions

    ###
    # get_colored_string
    # Returns the dot_str colored based on our range_hash.
    # range_hash is one of our color hashes, e.g. get_wind_range_colors
    # key is used to index each element in data_limited to get our value to compare with the range_hash.
    ##
    def get_colored_string(data_limited, key, dot_str, range_hash)
      color = nil
      prev_color = nil
      collect_str = ''
      colored_str = ''

      # Lita.logger.debug "data_limited: #{data_limited}"
      data_limited.each_with_index do |data, index|
        range_hash.keys.each do |range_hash_key|
          key.nil? ? d = data : d = data[key]
          if range_hash_key.cover? d    # Super secred cover sauce
            color = range_hash[range_hash_key]
            if index == 0
              prev_color = color
            end
          end
        end

        # If the color changed, let's update the collect_str
        unless color == prev_color
          colored_str += "\x03" + colors[prev_color].to_s + collect_str.to_s
          collect_str = ''
        end

        collect_str += dot_str[index]
        prev_color = color
      end

      # And get the last one.
      Lita.logger.debug "color: #{color} collect_str: #{collect_str}"
      if color.nil?
        colored_str += collect_str.to_s
      else
        colored_str += "\x03" + colors[color] + collect_str.to_s + "\x03"
      end
    end

    # this method lets us condense rain forcasts into smaller sets
    # it averages the values contained in a chunk of data perportionate the the limit set
    # then returns a new array of hashes containing those averaged values
    def condense_data(data, limit)
      return if limit >= data.length
      chunk_length = (data.length / limit.to_f).round
      results = []
      data.each_slice(chunk_length) do |chunk|
        chunk_results = {}
        condensed_chunk = collect_values(chunk)
        condensed_chunk.each do |k, v|
          if v[0].is_a?(Numeric)
            new_val = v.inject{ |sum,val| sum + val} / v.size
          elsif v[0].class == String
            new_val = v[0]
          end
          chunk_results[k] = new_val
        end
        results << chunk_results
      end
      results
    end

    # this method is simply to transform an array of hashes into a hash of arrays
    # kudos to Phrogz for the info here: http://stackoverflow.com/questions/5490952/merge-array-of-hashes-to-get-hash-of-arrays-of-values
    def collect_values(hashes)
      {}.tap{ |r| hashes.each{ |h| h.each{ |k,v| (r[k]||=[]) << v } } }
    end

    def get_dot_str(chars, data, min, differential, key)
      str = ''
      data.each do |datum|
        key.nil? ? d = datum : d = datum[key]
        percentage = get_percentage(d, differential, min)
        str += get_dot(percentage, chars)
      end
      str
    end

    def get_percentage(number, differential, min)
      if differential == 0
        percentage = number
      else
        percentage = (number.to_f - min) / (differential)
      end
      percentage
    end

    # °℃℉
    def get_dot(probability, char_array)
      if probability < 0 or probability > 1
        Lita.logger.error "get_dot Probably a probability problem: #{probability} should be between 0 and 1."
        return '?'
      end

      if probability == 0
        return char_array[0]
      elsif probability <= 0.10
        return char_array[1]
      elsif probability <= 0.25
        return char_array[2]
      elsif probability <= 0.50
        return char_array[3]
      elsif probability <= 0.75
        return char_array[4]
      elsif probability <= 1.00
        return char_array[5]
      end
    end

    def get_temperature(temp_c, scale = 'f')
      if @scale == 'c'
        #celcius(temp_c).to_s + '°C'
        temp_c.to_s + '°C'
      elsif @scale == 'k'
        kelvin(temp_c).to_s + 'K'
      else
        fahrenheit(temp_c).to_s + '°F'
      end
    end

    def get_speed(speed_metric)
      if @scale == 'f'
        miles(speed_metric).to_s + ' mph'
      else
        speed_metric.to_s + ' kph'
      end
    end

    def get_wind_speed(speed_metric)
      if @scale == 'f'
        miles(speed_metric.to_i * 3.6).round(2).to_s + ' mph'
      else
        (speed_metric.to_i * 3.6).round(2).to_s + ' kph'
      end
    end

    def get_distance(distance_metric, scale)
      if scale == 'f'
        miles(distance_metric).to_s + ' mi'
      else
        distance_metric.to_s + ' km'
      end
    end

    def get_accumulation(accum_mm)
      # if @scale == 'c' or @scale == 'k'
        accum_mm.to_f.round(0).to_s + 'mm'
      # else
      #   inches_from_mm(accum_mm).to_s + 'in'
      # end
    end

    def get_humidity(humidity_decimal)
      (humidity_decimal * 100).round(0).to_s + '%'
    end

    def celcius(degrees_c)
      #(0.5555555556 * (degrees_c.to_f - 32)).round(2)
      degrees_c.to_f.round(2)
    end

    def kelvin(degrees_c)
      #((degrees_c.to_f + 459.67) * 5/9).round(2)
      (degrees_c.to_f + 459.67).round(2)
    end

    def fahrenheit(degrees_c)
      ((degrees_c.to_f * 9/5) + 32).round(2)
    end

    def f_to_c(degrees_f)
      (degrees_f.to_f - 32) * 5/9.round(2)
    end

    def c_to_f(degrees_c)
      (degrees_c.to_f * 9 / 5) + 32.round(2)
    end

    def inches_from_mm(dist_mm)
      (dist_mm.to_f * 0.0393701).round(1)
    end

    def kilometers(miles)
      (miles * 1.6).round(2)
    end

    def miles(kilometers)
      (kilometers / 1.6).round(2)
    end

    def get_cardinal_direction_from_bearing(bearing)
      case bearing
        when 0..25
          'N'
        when 26..65
          'NE'
        when 66..115
          'E'
        when 116..155
          'SE'
        when 156..205
          'S'
        when 206..245
          'SW'
        when 246..295
          'W'
        when 296..335
          'NW'
        when 336..360
          'N'
      end
    end

    # This is a little weird, because the arrows are 180° rotated.  That's because the wind bearing is "out of the N" not "towards the N".
    def ansi_wind_arrows
      case robot.config.robot.adapter
        when :slack
          {'N'  => ':arrow_down:',
           'NE' => ':arrow_lower_left:',
           'E'  => ':arrow_left:',
           'SE' => ':arrow_upper_left:',
           'S'  => ':arrow_up:',
           'SW' => ':arrow_upper_right:',
           'W'  => ':arrow_right:',
           'NW' => ':arrow_lower_right:'
          }
        else
          {'N'  => '↓',
           'NE' => '↙',
           'E'  => '←',
           'SE' => '↖',
           'S'  => '↑',
           'SW' => '↗',
           'W'  => '→',
           'NW' => '↘'
          }
      end
    end

    def ascii_wind_arrows
      { 'N'  => 'v',
        'NE' => ',',
        'E'  => '<',
        'SE' => "\\",
        'S'  => '^',
        'SW' => '/',
        'W'  => '>',
        'NW' => '.'
      }
    end

    # A bit optimistic, but I really like the Cs.
    def get_other_scale(scale)
      if scale.downcase == 'c'
        'f'
      else
        'c'
      end
    end


    def make_fire(dot_str, maxtemps)
      maxtemps.each_with_index do |t, i|
        if t.to_f > 38.5
          dot_str[i] = "🔥"
        end
      end
      dot_str
    end

    # Turn intensity into a string.
    # intensity is like a 4 decimal float, we only care about the first couple.
    def get_intensity_str(pintensity)
      pintense_str = 'low'
      case pintensity * 100
      # when 0..20 then pintense_str = "low"
      when 21..50 then pintense_str = "moderate"
      when 51..999 then pintense_str = "hide ya pets hide ya kids"
      end
      pintense_str
    end

  end
end
