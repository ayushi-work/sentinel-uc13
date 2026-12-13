# Public ECR mirrors avoid Docker Hub rate limits in CodeBuild.
FROM public.ecr.aws/docker/library/golang:1.24 AS build
WORKDIR /src
COPY go.mod *.go ./
# vet and tests run here, so a failing test stops the pipeline before anything is pushed.
RUN go vet ./... && go test ./... && CGO_ENABLED=0 go build -o /app .

# Empty base image: just our binary, no shell or OS packages. Runs as non-root.
FROM gcr.io/distroless/static:nonroot
COPY --from=build /app /app
EXPOSE 8080
ENTRYPOINT ["/app"]
