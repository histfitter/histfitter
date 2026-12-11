FROM rootproject/root:6.36.00-ubuntu25.04 AS base

SHELL [ "/bin/bash", "-c" ]

# The base image's system Python has no pip and is marked externally managed
# (PEP 668), so install Python packages into a virtual environment instead.
# --system-site-packages keeps the system Python packages from the base image
# visible inside the venv. PyROOT is found via PYTHONPATH (/opt/root/lib).
ENV VIRTUAL_ENV=/opt/venv
ENV PATH=${VIRTUAL_ENV}/bin:${PATH}

USER root
WORKDIR /usr/local/

RUN mkdir build && \
    mkdir install && \
    mkdir workdir

# Add non-root user "docker" with relevant control and set up the Python venv.
# The base image already provides git and CMake (>= 3.21 is required), so no
# apt packages are installed. It has no ensurepip (python3-venv), so the venv is
# created without pip and pip is bootstrapped with get-pip.py.
# requirements.txt is bind-mounted rather than copied so it does not end up in
# an image layer.
RUN --mount=type=bind,source=requirements.txt,target=/tmp/requirements.txt \
    echo "source /opt/root/bin/thisroot.sh" > /etc/profile.d/10-thisroot.sh && \
    useradd --shell /bin/bash -m docker && \
    cp /root/.profile /home/docker/ && \
    cp /root/.bashrc /home/docker/ && \
    chown -R --from=root docker /home/docker && \
    chown -R --from=root docker /usr/local/build && \
    chown -R --from=root docker /usr/local/install && \
    chown -R --from=root docker /usr/local/workdir && \
    python3 -m venv --without-pip --system-site-packages ${VIRTUAL_ENV} && \
    curl -sSL https://bootstrap.pypa.io/get-pip.py | python - --no-cache-dir && \
    python -m pip --no-cache-dir install --upgrade pip setuptools wheel pytest-order && \
    python -m pip --no-cache-dir install --requirement /tmp/requirements.txt

# Build HistFitter, make $HOME/.local/bin for .profile to find and add to PATH,
# automatically source HistFitter setup.sh
# thisroot.sh is sourced here for the build; /etc/profile.d/10-thisroot.sh
# (above) sources it for the login shells started by the ENTRYPOINT at runtime.
# /etc/profile.d/20-histfitter.sh then sets up the HistFitter environment in
# /usr/local/workdir for every container (run after 10-thisroot.sh, as
# /etc/profile runs these scripts in name order).
# The source is bind-mounted only for this step (writes to it are discarded),
# so it never ends up in an image layer and the install is tested without it.
# The build directory is deleted for the same reason.
WORKDIR /usr/local
RUN --mount=type=bind,source=.,target=/usr/local/HistFitter,rw \
    source /opt/root/bin/thisroot.sh && \
    root --version && \
    gcc --version && \
    g++ --version && \
    python --version --version && \
    cmake --version && \
    cd build && \
    cmake -DHISTFITTER_INSTALL_TESTS=ON -DCMAKE_INSTALL_PREFIX=/usr/local/install /usr/local/HistFitter && \
    make -j$(($(nproc) - 1)) install && \
    cd .. && \
    rm -rf build && \
    cd workdir && \
    . ../install/bin/setup_histfitter.sh -e -t && \
    echo ". /usr/local/install/bin/setup_histfitter.sh -p /usr/local/workdir -e -t" > /etc/profile.d/20-histfitter.sh && \
    mkdir -p ${HOME}/.local/bin

WORKDIR /usr/local/workdir

ENTRYPOINT ["/bin/bash", "-l", "-c"]
CMD ["/bin/bash"]
