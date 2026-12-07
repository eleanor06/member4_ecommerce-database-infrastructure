# PostgreSQL High Availability Cluster for an E-Commerce Platform

## Project Overview

This project implements a highly available PostgreSQL database infrastructure for a distributed e-commerce platform.

It uses PostgreSQL replication and repmgr for cluster management, monitoring, and automatic failover.

## System Architecture

The infrastructure consists of three Proxmox LXC containers:

| Container | Hostname | Role | IP Address |
|---|---|---|---|
| CT112 | db-standby | Database node | 192.168.56.103 |
| CT113 | db-primary | Database node | 192.168.56.104 |
| CT114 | db-witness | Witness node | 192.168.56.105 |

## Technologies Used

- Proxmox VE
- Debian 12
- PostgreSQL 15
- repmgr 5.3.3
- Physical Streaming Replication
- Linux LXC Containers

## Main Features

- PostgreSQL physical streaming replication.
- High-availability cluster architecture.
- Automatic failover management using repmgr.
- Witness node for cluster monitoring.
- Database availability and role monitoring.

## Implementation Environment

The database nodes run in Debian 12 LXC containers hosted on Proxmox VE.

PostgreSQL provides the database engine, while repmgr manages replication and high-availability operations.

## Security

Database passwords, private keys, and authentication credentials must not be committed to the repository.

## Project Scope

This project focuses on the database infrastructure and high-availability layer of a distributed e-commerce platform.
