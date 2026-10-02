'''OpenWeather forecast dates must be grouped in the event's local timezone.'''

import unittest
from datetime import date
from unittest.mock import Mock, patch

from enrichers.weather import openweather


class OpenWeatherTests(unittest.TestCase):
    def tearDown(self):
        openweather._fetch_5day.cache_clear()

    def test_utc_evening_forecast_belongs_to_next_korean_day(self):
        response = Mock()
        response.json.return_value = {
            'city': {'timezone': 9 * 3600},
            'list': [{
                'dt': 1789664400,  # 2026-09-17 17:00 UTC = 09-18 02:00 KST
                'dt_txt': '2026-09-17 17:00:00',
                'main': {'temp': 25.0},
                'pop': 0.8,
                'weather': [{
                    'main': 'Rain', 'description': '비',
                }],
            }],
        }
        response.raise_for_status.return_value = None
        with patch.object(openweather.requests, 'get', return_value=response):
            forecasts = openweather._fetch_5day(37.5, 127.0)

        self.assertNotIn(date(2026, 9, 17).isoformat(), forecasts)
        self.assertTrue(forecasts[date(2026, 9, 18).isoformat()].rain_expected)


if __name__ == '__main__':
    unittest.main()
