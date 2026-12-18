# Lists the data centres (availability zones) in the region
data "aws_availability_zones" "available" {
  state = "available"
}

# 1. VPC: your own private network inside AWS
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16" # 65,536 private addresses: 10.0.0.0 - 10.0.255.255
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "observability-lab-vpc" }
}

# 2. Internet gateway: the VPC's door to the internet
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "observability-lab-igw" }
}

# 3. Subnet: a slice of the VPC in one data centre
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24" # 256 addresses: 10.0.1.0 - 10.0.1.255
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true # servers here get a public IP

  tags = { Name = "observability-lab-public" }
}

# 4. Route table: "traffic for anywhere else goes out through the internet gateway"
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "observability-lab-public-rt" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# 5. Security group: the server's firewall
resource "aws_security_group" "server" {
  name        = "observability-lab-server"
  description = "Grafana from my IP only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "Grafana, from my IP only"
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  egress {
    description = "Server may reach the internet (GitHub, Docker Hub, Slack, AWS APIs)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1" # all protocols
    cidr_blocks = ["0.0.0.0/0"]
  }
}