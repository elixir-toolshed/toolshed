# SPDX-FileCopyrightText: 2024 Frank Hunleth
#
# SPDX-License-Identifier: Apache-2.0
#
defmodule Toolshed.GeoTest do
  use ExUnit.Case
  import ExUnit.CaptureIO

  test "geo/1 requests JSON and formats the response" do
    output =
      geo_output(~s"""
      {
        "now": "2024-06-20T02:19:59.878Z",
        "time_zone": "Etc/UTC",
        "latitude": "-27.46790",
        "longitude": "153.03250",
        "country": "AU",
        "country_region": "QLD",
        "city": "Brisbane",
        "address": "103.216.220.102:11591"
      }
      """)

    assert output =~ "UTC Time  : 2024-06-20 02:19:59.878"
    assert output =~ "Local time: 2024-06-20 02:19:59.878Z"
    assert output =~ "Location  : Brisbane, QLD, AU"
    assert output =~ "https://www.openstreetmap.org/?mlat=-27.46790&mlon=153.03250"
    assert output =~ "Public IP : 103.216.220.102\n"
  end

  test "geo/1 accepts JSON without optional fields" do
    output = geo_output(~s({"now":"2024-06-20T02:19:59.878Z"}))

    assert output =~ "UTC Time  : 2024-06-20 02:19:59.878"
    refute output =~ "Local time:"
    refute output =~ "Map       :"
    refute output =~ "Public IP :"
  end

  test "geo/1 returns at least the time" do
    # Everything else is optional unfortunately
    assert capture_io(&Toolshed.geo/0) =~ "UTC Time  : "
  end

  test "geo/1 supports overriding the server" do
    assert capture_io(fn ->
             Toolshed.geo(whenwhere_url: "http://toolshed-test.invalid")
           end) =~ "nxdomain"
  end

  test "geo/1 can time out" do
    assert capture_io(fn -> Toolshed.geo(timeout: 1) end) =~ "timeout"
  end

  defp geo_output(body) do
    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, packet: :line, active: false, ip: {127, 0, 0, 1}])

    on_exit(fn -> :gen_tcp.close(listener) end)
    {:ok, port} = :inet.port(listener)

    server =
      Task.async(fn ->
        {:ok, socket} = :gen_tcp.accept(listener, 5_000)

        request =
          Stream.repeatedly(fn ->
            {:ok, line} = :gen_tcp.recv(socket, 0, 5_000)
            line
          end)
          |> Enum.take_while(&(&1 != "\r\n"))
          |> IO.iodata_to_binary()

        :ok =
          :gen_tcp.send(socket, [
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ",
            Integer.to_string(byte_size(body)),
            "\r\nConnection: close\r\n\r\n",
            body
          ])

        :gen_tcp.close(socket)
        request
      end)

    output =
      capture_io(fn -> Toolshed.geo(whenwhere_url: "http://127.0.0.1:#{port}/") end)

    assert Task.await(server) =~ "content-type: application/json\r\n"
    output
  end
end
