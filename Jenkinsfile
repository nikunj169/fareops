// FareOps CI/CD on Jenkins: GitHub push -> lint + tests -> build 4 images -> Trivy gate ->
// push to Docker Hub -> commit the new tags to fareops-gitops (Flux + Argo Rollouts deploy).
//
// Jenkins credentials (Manage Jenkins -> Credentials), never stored in this repo:
//   dockerhub     Username with password  Docker Hub user + access token (Read & Write)
//   gitops-token  Secret text             fine-grained PAT, fareops-gitops Contents: read and write
// Job setup and the GitHub webhook are described in docs/jenkins.md.
pipeline {
    agent any

    triggers {
        githubPush()                  // "GitHub hook trigger for GITScm polling"
    }

    options {
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
        timeout(time: 90, unit: 'MINUTES')
    }

    parameters {
        booleanParam(name: 'DEPLOY', defaultValue: true,
                     description: 'Commit the new image tags to fareops-gitops (main branch only)')
        string(name: 'PLATFORMS', defaultValue: 'linux/arm64',
               description: 'Image platforms, e.g. linux/arm64 or linux/amd64,linux/arm64')
    }

    environment {
        PATH = "/opt/homebrew/bin:/usr/local/bin:${env.PATH}"
        GITOPS_REPO = 'nikunj169/fareops-gitops'
        SERVICES = 'fare-api trainer loop-controller mlflow'
        TRIVY_IMAGE = 'aquasec/trivy:0.76.2'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.TAG = sh(script: 'git rev-parse --short=7 HEAD', returnStdout: true).trim()
                    def branch = env.BRANCH_NAME ?: env.GIT_BRANCH ?: ''
                    env.IS_MAIN = (branch == 'main' || branch.endsWith('/main')).toString()
                }
                echo "commit ${env.TAG}, main branch: ${env.IS_MAIN}"
            }
        }

        stage('Lint and test') {
            steps {
                sh '''
                    python3.11 -m venv .venv-ci
                    . .venv-ci/bin/activate
                    pip install -q --upgrade pip
                    pip install -q -e services/common
                    pip install -q -r services/trainer/requirements.txt \
                                   -r services/fare-api/requirements.txt \
                                   -r services/loop-controller/requirements.txt \
                                   pytest==9.1.1 ruff==0.17.0 httpx==0.28.1
                    ruff check services scripts
                    mkdir -p reports
                    pytest -q --junitxml=reports/pytest.xml
                '''
            }
            post {
                always { junit allowEmptyResults: true, testResults: 'reports/pytest.xml' }
            }
        }

        stage('Build images') {
            steps {
                sh '''
                    for svc in $SERVICES; do
                        docker build -f "services/$svc/Dockerfile" -t "fareops-$svc:$TAG" services
                    done
                '''
            }
        }

        stage('Trivy scan') {
            steps {
                // Same gate as GitHub Actions: fixable CRITICAL vulnerabilities fail the build.
                sh '''
                    for svc in $SERVICES; do
                        docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
                            -v fareops-trivy-cache:/root/.cache "$TRIVY_IMAGE" image \
                            --severity CRITICAL --ignore-unfixed --exit-code 1 --no-progress \
                            "fareops-$svc:$TAG"
                    done
                '''
            }
        }

        stage('Push to Docker Hub') {
            when { environment name: 'IS_MAIN', value: 'true' }
            steps {
                withCredentials([usernamePassword(credentialsId: 'dockerhub',
                                                  usernameVariable: 'DH_USER', passwordVariable: 'DH_TOKEN')]) {
                    sh '''
                        echo "$DH_TOKEN" | docker login -u "$DH_USER" --password-stdin
                        for svc in $SERVICES; do
                            docker buildx build --platform "$PLATFORMS" --push \
                                -f "services/$svc/Dockerfile" \
                                -t "docker.io/$DH_USER/fareops-$svc:$TAG" \
                                -t "docker.io/$DH_USER/fareops-$svc:latest" services
                        done
                    '''
                    script { env.IMAGE_PREFIX = "docker.io/${DH_USER}/fareops" }
                }
            }
        }

        stage('Deploy (GitOps commit)') {
            when {
                allOf {
                    environment name: 'IS_MAIN', value: 'true'
                    expression { params.DEPLOY }
                }
            }
            steps {
                withCredentials([string(credentialsId: 'gitops-token', variable: 'GITOPS_TOKEN')]) {
                    sh '''
                        rm -rf gitops
                        git -c credential.helper='!f() { echo username=x-access-token; echo "password=$GITOPS_TOKEN"; }; f' \
                            clone --depth 1 "https://github.com/$GITOPS_REPO.git" gitops
                        python3 scripts/set_marker.py gitops/apps/fare-api/rollout.yaml fare-api-image "$IMAGE_PREFIX-fare-api:$TAG"
                        python3 scripts/set_marker.py gitops/apps/loop-controller.yaml loop-controller-image "$IMAGE_PREFIX-loop-controller:$TAG"
                        python3 scripts/set_marker.py gitops/apps/loop-controller.yaml trainer-image "$IMAGE_PREFIX-trainer:$TAG"
                        python3 scripts/set_marker.py gitops/apps/mlflow.yaml mlflow-image "$IMAGE_PREFIX-mlflow:$TAG"
                        cd gitops
                        git config user.name "fareops-jenkins"
                        git config user.email "fareops-jenkins@users.noreply.github.com"
                        git add -A
                        if git diff --cached --quiet; then echo "nothing to deploy"; exit 0; fi
                        git commit -m "deploy: nikunj169/fareops@$TAG (jenkins)"
                        for i in 1 2 3; do
                            git -c credential.helper='!f() { echo username=x-access-token; echo "password=$GITOPS_TOKEN"; }; f' \
                                pull --rebase && \
                            git -c credential.helper='!f() { echo username=x-access-token; echo "password=$GITOPS_TOKEN"; }; f' \
                                push && exit 0
                            sleep 5
                        done
                        exit 1
                    '''
                }
            }
        }
    }

    post {
        always {
            sh 'docker logout >/dev/null 2>&1 || true; rm -rf gitops'
        }
    }
}
