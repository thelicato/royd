# Networking, quotas and alerts

Android 15 uses the IPv4 address, routes and DNS settings assigned by Docker to `eth0`. The runtime works with the default bridge and with Docker embedded DNS on a user-defined bridge. Use [runtime usage](runtime.md) for container and ADB setup and the [host requirements](hardware-contract.md) to check kernel compatibility.

## Traffic accounting and limits

- Interface accounting counts IP bytes, including traffic that reaches the accounting hook before quota rejection. It does not count Ethernet headers.
- An active interface quota shares one byte budget across incoming and outgoing traffic. A packet that cannot fit is dropped as a whole. A limit can affect ADB traffic as well as ordinary apps. You can still use `docker exec` to inspect the instance when network access is blocked.
- Global and associated alerts report usage thresholds. Quotas enforce limits in the packet path. Alerts are sampled and delivery can lag behind traffic.
- UID policy and Data Saver use Android's normal permission checks. The public integer `NetworkStatsManager` APIs do not expose Ethernet history.

This scope covers one Docker-managed IPv4 interface. See [networking and storage limitations](known-limitations.md#networking-and-storage) for restart, history and compatibility limits. Maintainers can find the implementation details and packet checks in [network quota validation](maintainers/network-quotas.md).
