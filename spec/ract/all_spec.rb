# frozen_string_literal: true

RSpec.describe 'Ract.all' do
  it 'returns the values in the order of the tasks, not of the finish' do
    tasks = [0.2, 0.1, 0].map { |time| Ract.go { Work.nap(time) } }

    expect(Ract.all(tasks)).to eq([0.2, 0.1, 0])
  end

  it 'accepts tasks one by one, in a list, or both' do
    one = Ract.go { 1 }
    two = Ract.go { 2 }

    expect([Ract.all(one, two), Ract.all([one, two]), Ract.all(one, [two])]).to all(eq([1, 2]))
  end

  it 'mixes go and async' do
    expect(Ract.all(Ract.go { 1 }, Ract.background { 2 })).to eq([1, 2])
  end

  it 'returns an empty list without tasks' do
    expect([Ract.all, Ract.all([])]).to eq([[], []])
  end

  it 'does not change the list of the caller' do
    tasks = [Ract.go { 1 }].freeze

    expect(Ract.all(tasks)).to eq([1])
  end

  it 'keeps a list that is the value of a task' do
    expect(Ract.all(Ract.go { [1, 2] }, Ract.go { [] })).to eq([[1, 2], []])
  end

  it 'raises the first error in order' do
    tasks = [Ract.go { 1 }, Ract.go { Work.fail('first') }, Ract.go { Work.fail('second') }]

    expect { Ract.all(tasks) }.to raise_error(RuntimeError, 'first')
  end

  it 'refuses what is not a task' do
    expect { Ract.all(Ract.go { 1 }, 2) }.to raise_error(ArgumentError, 'Ract.all: expected tasks, got Integer')
  end

  it 'is also take' do
    expect(Ract.take(Ract.go { 1 }, Ract.go { 2 })).to eq([1, 2])
  end

  it 'shares one timeout among all the tasks' do
    tasks = [0.2, 0.4, 0.6].map { |time| Ract.go { Work.nap(time) } }
    time = seconds { expect { Ract.all(tasks, timeout: 0.3) }.to raise_error(Ract::TimeoutError) }

    expect(time).to be_between(0.29, 0.39)
  end

  it 'returns the values that are ready before the timeout' do
    expect(Ract.all(Ract.go { 1 }, Ract.go { 2 }, timeout: 5)).to eq([1, 2])
  end
end
